require 'json'
require 'rack'
require 'base64'
require 'stringio'
require 'ipaddr'

$app ||= Rack::Builder.parse_file("#{__dir__}/config.ru")

RELATIVE_URL_ROOT = ENV['RAILS_RELATIVE_URL_ROOT']

def trusted_cloudfront_request?(request_context)
  role = ENV['CLOUDFRONT_SIGNER_ROLE_ARN'].to_s
  return false unless role.match?(%r{\Aarn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_-]+\z})

  prefix = role.sub(':iam:', ':sts:').sub(':role/', ':assumed-role/') + '/'
  caller = request_context.dig('authorizer', 'iam', 'userArn').to_s
  caller.start_with?(prefix) && caller.delete_prefix(prefix).match?(%r{\A[^/]+\z})
end

def client_ip_from(request_context, request_headers)
  if trusted_cloudfront_request?(request_context)
    ip = request_headers['x-schengen-client-ip'].to_s
    return IPAddr.new(ip).to_s unless ip.empty?
  end
  request_context.fetch('http')['sourceIp']
rescue IPAddr::InvalidAddressError
  request_context.fetch('http')['sourceIp']
end

# Buffer Rack's enumerable responses for API Gateway HTTP API payload v2.
# Streaming (call-only) bodies require a different Lambda integration.
def lambda_response(status, headers, body, head: false)
  content = String.new(encoding: Encoding::BINARY)
  begin
    raise 'Streaming Rack bodies are not supported by this Lambda integration' unless body.respond_to?(:each)

    body.each { |part| content << part } unless head
  ensure
    body.close if body.respond_to?(:close)
  end

  text = content.dup.force_encoding(Encoding::UTF_8)
  base64 = !content.empty? && (is_binary_content?(headers) || !text.valid_encoding?)
  response = {
    'statusCode' => status,
    'headers' => headers.reject { |key, _| key == 'set-cookie' }.transform_values { |value| Array(value).join(',') },
    'body' => base64 ? Base64.strict_encode64(content) : text,
    'isBase64Encoded' => base64
  }
  cookies = headers['set-cookie']
  response['cookies'] = Array(cookies) if cookies
  response
end

def serve_static_file(path, method: 'GET')
  status, headers, body = Rack::Files.new(File.join(__dir__, 'public')).call(
    'PATH_INFO' => path, 'SCRIPT_NAME' => '', 'REQUEST_METHOD' => method
  )
  if status == 200 && File.extname(path).downcase == '.txt'
    content_type_header = headers.keys.find { |key| key.casecmp('content-type').zero? } || 'content-type'
    headers = headers.merge(content_type_header => 'text/plain; charset=utf-8')
  end
  lambda_response(status, headers, body, head: method == 'HEAD')
end

# Function to determine if content type is binary
def is_binary_content?(headers)
  content_type = headers['content-type']

  # Return true if Content-Type header is not present
  return true if content_type.nil?

  binary_mime_types = [
    'application/octet-stream',
    'application/pdf',
    'application/zip',
    'application/gzip',
    'application/font*',
    'image/*',
    'audio/*',
    'video/*',
    'text/plain',
    'application/x-binary',
    'application/x-tar',
    'application/x-rar-compressed'
  ]

  binary_mime_types.any? do |pattern|
    content_type.include?(pattern.sub('*', ''))
  end
end


def handler(event:, context:)
  # Retrieve HTTP request parameters conforming to Lambda proxy integration input format 2.0 of AWS API Gateway HTTP API
  # https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-lambda.html#http-api-develop-integrations-lambda.proxy-format
  requestContext = event.fetch('requestContext')
  if (ENV['AWS_LAMBDA_FUNCTION_NAME'] || ENV['CLOUDFRONT_SIGNER_ROLE_ARN']) && !trusted_cloudfront_request?(requestContext)
    return { 'statusCode' => 403, 'headers' => { 'cache-control' => 'private, no-store' }, 'body' => 'Forbidden' }
  end
  http = requestContext.fetch('http')
  httpMethod = http.fetch('method')
  protocol = http['protocol'] || 'HTTP/1.1'
  path = http.fetch('path')

  # In input format 2.0, the path always contains a stage
  stage = requestContext['stage'] || '$default'
  if stage != '$default'
    path = path.sub(/\A\/#{Regexp.escape(stage)}(?=\/|\z)/, '')
    path = '/' if path.empty?
  end

  # Explicitly serve static SEO files as static files
  # These must be handled before API format checking since .txt and .xml are considered API formats
  # Handle crawler and security policy files before API format checking.
  static_policy_files = [
    '/robots.txt', '/llms.txt', '/llms-full.txt', '/ads.txt',
    '/ai.txt', '/.well-known/ai.txt',
    '/security.txt', '/.well-known/security.txt', '/humans.txt'
  ]
  static_site_document = path == '/openapi.json' || path == '/sitemap.xml' || path.start_with?('/sitemap')
  if static_policy_files.include?(path) || static_site_document
    response = serve_static_file(path, method: httpMethod)
    return response if response['statusCode'] != 404
  end
  
  # Check if the request is for a static file
  # Only serve actual static files (assets, public directory, or file extensions that aren't API formats)
  extname = File.extname(path)
  is_api_format = ['.json', '.xml', '.csv', '.js', '.html', '.txt'].include?(extname)
  
  if (path.start_with?('/assets/') || path.start_with?('/public/')) || (extname != '' && !is_api_format)
    # Serve static files directly
    response = serve_static_file(path, method: httpMethod)
    return response if response['statusCode'] != 404
  end

  requestTimeEpoch = requestContext['timeEpoch']

  rawQueryString = event['rawQueryString'] || ''
  cookies = event['cookies'] || []

  requestHeaders = event.fetch('headers')
  host = requestHeaders['x-forwarded-host'] || requestHeaders.fetch('host')
  port = requestHeaders.fetch('x-forwarded-port')
  scheme = requestHeaders['cloudfront-forwarded-proto'] || requestHeaders.fetch('x-forwarded-proto')
  client_ip = client_ip_from(requestContext, requestHeaders)

  requestBody = event['body'] || ''
  if event['isBase64Encoded']
    requestBody = Base64.decode64(requestBody)
  end
  requestBodyContent = StringIO.new(requestBody.b)

  # Set environment for Rack application
  # https://github.com/rack/rack/blob/main/SPEC.rdoc
  env = {
    Rack::REQUEST_METHOD => httpMethod,
    Rack::SCRIPT_NAME => RELATIVE_URL_ROOT || '',
    Rack::PATH_INFO => path,
    Rack::QUERY_STRING => rawQueryString,
    Rack::SERVER_NAME => host,
    Rack::SERVER_PORT => port,
    Rack::SERVER_PROTOCOL => protocol,
    'REMOTE_ADDR' => client_ip,

    Rack::RACK_URL_SCHEME => scheme,
    Rack::RACK_INPUT => requestBodyContent,
    Rack::RACK_ERRORS => $stderr,

    # Escape hatch for access to the context and event of Lambda function
    'schengen.client_ip' => client_ip,
    'lambda.context' => context,
    'lambda.event' => event,
  }

  # Add request headers to environment based on Rack specification
  requestHeaders.each_pair do |key, value|
    name = key.upcase.gsub('-', '_')
    header = case name
      when 'CONTENT_TYPE', 'CONTENT_LENGTH'
        name
      else
        "HTTP_#{name}"
    end
    env[header] = value
  end

  # Trust the decoded Lambda event body over forwarded Content-Length headers so
  # Rack/Rails sees the actual request size after API Gateway normalization.
  env['CONTENT_LENGTH'] = requestBody.bytesize.to_s

  if cookies.any?
    env['HTTP_COOKIE'] = cookies.join('; ')
  end

  env['HTTP_X_REQUEST_ID'] ||= context.aws_request_id
  env['HTTP_X_REQUEST_START'] ||= "t=#{requestTimeEpoch}" if requestTimeEpoch

  status, response_headers, response_body = $app.call(env)
  lambda_response(status, response_headers, response_body, head: httpMethod == 'HEAD')
rescue StandardError => exception
  warn "Lambda HTTP error: #{exception.class}: #{exception.message}"
  { 'statusCode' => 500, 'body' => 'Internal Server Error' }
end
