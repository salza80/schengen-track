from contextvars import ContextVar
import base64
import csv
import hashlib
import json
import os
import re
import ipaddress
from pathlib import Path
import xml.etree.ElementTree as ET
import urllib.error
import urllib.parse
import urllib.request
import uuid
from typing import Any, Optional

try:
    from awslabs.mcp_lambda_handler import MCPLambdaHandler
except ImportError:
    from local_mcp import MCPLambdaHandler


SERVER_VERSION = "0.2.0"
DEFAULT_API_BASE_URL = "https://schengen-calculator.com"
CALCULATION_API_URLS = {
    "https://schengen-calculator.com": "https://schengen-calculator.com/api/v1/calculations",
    "https://test.schengen-calculator.com": "https://test.schengen-calculator.com/api/v1/calculations",
}
AGENT_SOURCE = "mcp"
AGENT_SOURCE_HEADER = "x-schengen-agent-source"
AGENT_AUTH_HEADER = "x-schengen-agent-auth"
AGENT_CLIENT_ID_HEADER = "x-schengen-agent-client-id"
AGENT_AUTH_ENV = "SCHENGEN_AGENT_AUTH_HEADER"
AGENT_AUTH_PARAM_ENV = "SCHENGEN_AGENT_AUTH_PARAM"
CLOUDFRONT_CLIENT_IP_HEADER = "x-schengen-client-ip"
DEFAULT_MAX_REQUEST_BYTES = 64 * 1024
GA_EVENT_CREATE_CALCULATION = "mcp_create_schengen_calculation_called"
GA_EVENT_LIST_SUPPORTED_COUNTRIES = "mcp_list_supported_countries_called"
GA_EVENT_TOOLS_LIST = "mcp_tools_list_called"
_GA_API_SECRET_CACHE = None
_SSM_PARAMETER_CACHE: dict[str, str] = {}
_GA_CLIENT_ID: ContextVar[Optional[str]] = ContextVar("ga_client_id", default=None)
_SUPPORTED_COUNTRIES_CACHE: dict[str, dict[str, Any]] = {}

# Rails owns the canonical country dataset at src/db/data/countries.xml.
# The MCP Lambda Docker build copies that file into /var/task/countries.xml,
# while local tests/dev read the Rails file directly when no packaged copy exists.
PACKAGED_COUNTRIES_XML_PATH = Path(__file__).with_name("countries.xml")
LOCAL_CANONICAL_COUNTRIES_XML_PATH = Path(__file__).resolve().parents[1] / "src" / "db" / "data" / "countries.xml"

PASSPORT_INSTRUCTIONS = (
    "Ask which passport will be used if missing, unclear or several passports are mentioned. "
    "Never infer it from residence, birthplace, territory or itinerary. Never default to US or request a passport number or scan. "
    "For a Guam resident visiting France, use FR for the destination and ask about the passport. "
    "Only set user.passport to US if a US passport is confirmed."
)

CREATE_CALCULATION_SCHEMA = {
    "name": "create_schengen_calculation",
    "description": (
        "Create a guest Schengen 90/180-day calculation using list_supported_passports for user.passport and list_supported_countries for destinations. "
        f"{PASSPORT_INSTRUCTIONS} A day count does not establish visa eligibility or permission to enter. "
        "Report overstay_days across all trips separately from peak_window_excess_days in one 180-day window. "
        "Days used and remaining are the balance on reference_date, even if an earlier trip exceeded the limit. "
        "Always report when a visa is generally required, even with tracking off. "
        "Gibraltar is not a Schengen member. Preserve the Gibraltar scope notice and official link when returned; "
        "do not infer residence or permission to enter from a passport. "
        "Preserve passport guidance, conditions and official links. If status is not_applicable, report that the standard allowance does not apply. "
        "Returns assistant-ready text plus a website link the user can open to review, edit, or save the calculation. "
        "After calling this tool, show the returned website link to the user so they can check the calculation."
    ),
    "inputSchema": {
        "type": "object",
        "properties": {
            "user": {
                "type": "object",
                "description": "Traveler details with the passport category selected by the traveler.",
                "properties": {
                    "first_name": {
                        "type": "string",
                        "description": "Optional traveler first name. Use Guest if unknown.",
                        "examples": ["Sam"],
                    },
                    "last_name": {
                        "type": "string",
                        "description": "Optional traveler last name. Use Traveler if unknown.",
                        "examples": ["Traveler"],
                    },
                    "visa_tracking_enabled": {
                        "type": "boolean",
                        "default": False,
                        "description": (
                            "Only enable if the traveler asks for visa tracking in the planner. "
                            "Available for visa-required and conditional passports. Visa records are optional "
                            "and supplying them does not enable tracking."
                        ),
                    },
                    "passport": {
                        "type": "string",
                        "description": (
                            "Passport code from list_supported_passports, e.g. US, GB, AU or GB-BOTC. "
                            f"{PASSPORT_INSTRUCTIONS}"
                        ),
                        "pattern": "^[A-Z]{2}(?:-[A-Z]{2,4})?$",
                        "examples": ["US", "GB", "GB-BOTC"],
                    },
                },
                "required": ["passport"],
                "additionalProperties": False,
            },
            "trips": {
                "type": "array",
                "description": (
                    "Schengen and non-Schengen visits. Entry and exit dates both count as days present. "
                    "Use uppercase ISO country codes only; do not pass country names, cities, or demonyms."
                ),
                "minItems": 1,
                "maxItems": 50,
                "items": {
                    "type": "object",
                    "properties": {
                        "country_code": {
                            "type": "string",
                            "description": (
                                "Uppercase ISO 3166-1 alpha-2 visited-country code, e.g. FR, DE. "
                                "Do not pass country names like France, cities like Paris, or demonyms like French."
                            ),
                            "pattern": "^[A-Z]{2}$",
                            "examples": ["FR", "DE"],
                        },
                        "entry_date": {
                            "type": "string",
                            "description": "Entry date in YYYY-MM-DD format. The entry date counts as a Schengen day.",
                            "format": "date",
                            "examples": ["2026-07-01"],
                        },
                        "exit_date": {
                            "type": "string",
                            "description": "Exit date in YYYY-MM-DD format. The exit date counts as a Schengen day.",
                            "format": "date",
                            "examples": ["2026-07-20"],
                        },
                    },
                    "required": ["country_code", "entry_date", "exit_date"],
                    "additionalProperties": False,
                },
            },
            "visas": {
                "type": "array",
                "description": "Optional short-stay visa records. Dates are YYYY-MM-DD.",
                "maxItems": 20,
                "items": {
                    "type": "object",
                    "properties": {
                        "visa_type": {
                            "type": "string",
                            "description": "Visa type. Usually S for short-stay.",
                            "examples": ["S"],
                        },
                        "start_date": {
                            "type": "string",
                            "description": "Visa validity start date in YYYY-MM-DD format.",
                            "format": "date",
                            "examples": ["2026-01-01"],
                        },
                        "end_date": {
                            "type": "string",
                            "description": "Visa validity end date in YYYY-MM-DD format.",
                            "format": "date",
                            "examples": ["2026-12-31"],
                        },
                        "no_entries": {
                            "type": "integer",
                            "minimum": 0,
                            "maximum": 2147483647,
                            "description": "Number of entries allowed. Use 0 only for confirmed unlimited entries. If unknown, ask the traveller or omit this visa.",
                            "examples": [0],
                        },
                    },
                    "required": ["start_date", "end_date", "no_entries"],
                    "additionalProperties": False,
                },
            },
        },
        "required": ["user", "trips"],
        "additionalProperties": False,
        "examples": [
            {
                "user": {"first_name": "Sam", "last_name": "Traveler", "passport": "US"},
                "trips": [
                    {"country_code": "FR", "entry_date": "2026-07-01", "exit_date": "2026-07-10"},
                    {"country_code": "DE", "entry_date": "2026-08-01", "exit_date": "2026-08-15"},
                ],
            }
        ],
    },
}

LIST_COUNTRIES_SCHEMA = {
    "name": "list_supported_countries",
    "description": (
        "Look up visited destinations for trips[].country_code. Use list_supported_passports for the traveler."
    ),
    "inputSchema": {
        "type": "object",
        "properties": {},
        "required": [],
        "additionalProperties": False,
    },
}

mcp = MCPLambdaHandler(name="schengen-calculator-mcp", version=SERVER_VERSION)


@mcp.tool()
def create_schengen_calculation(
    user: dict[str, Any],
    trips: list[dict[str, Any]],
    visas: list[dict[str, Any]] = None,
) -> str:
    """Create a guest Schengen calculation. Include the returned website link and any Gibraltar scope notice.

    Args:
        user: Object with the selected code in user.passport, e.g. US, GB or GB-BOTC. Do not pass country names, cities, or demonyms.
            Set user.visa_tracking_enabled to true only on request. Tracking defaults off.
        trips: Array of visits. trips[].country_code must be an uppercase ISO 3166-1 alpha-2 visited-country code, e.g. FR, DE. Dates must be YYYY-MM-DD. Entry and exit both count.
        visas: Optional visa records with YYYY-MM-DD dates and an explicit no_entries count.
            Use 0 only for confirmed unlimited entries. Omit a visa if the limit is unknown.
    """
    payload = {
        "user": user,
        "trips": trips,
        "visas": visas or [],
    }
    result = post_calculation(payload)
    track_ga_event(
        GA_EVENT_CREATE_CALCULATION,
        {
            "upstream_status": result.get("status"),
            "http_status": result.get("http_status", 201 if result.get("status") != "error" else None),
            "trip_count": len(trips or []),
            "visa_count": len(visas or []),
        },
    )
    return format_tool_response(result)


@mcp.tool()
def list_supported_countries() -> str:
    """Return supported countries as JSON with code, name and schengen fields."""
    payload = supported_countries_payload()
    countries = payload["countries"]
    track_ga_event(
        GA_EVENT_LIST_SUPPORTED_COUNTRIES,
        {
            "country_count": len(countries),
            "schengen_country_count": sum(1 for country in countries if country["schengen"]),
        },
    )
    return json.dumps(payload, ensure_ascii=False, sort_keys=True)


@mcp.resource(
    "schengen://supported-countries",
    name="Supported countries",
    description="Destination codes for trips[].country_code only. Use schengen://supported-passports for user.passport.",
    mime_type="application/json",
)
def supported_countries_resource() -> str:
    return json.dumps(supported_countries_payload(), ensure_ascii=False, sort_keys=True)


@mcp.tool()
def list_supported_passports() -> str:
    """Look up user.passport by passport category. Ask the traveler if ambiguous."""
    path = Path(__file__).with_name("passports.csv")
    if not path.exists():
        path = LOCAL_CANONICAL_COUNTRIES_XML_PATH.with_name("passports.csv")
    with path.open(encoding="utf-8", newline="") as source:
        entries = [{"code": row["code"], "name": row["name"]} for row in csv.DictReader(source)]
    return json.dumps({"passports": entries}, ensure_ascii=False, sort_keys=True)


@mcp.resource(
    "schengen://supported-passports",
    name="Supported passports",
    description=f"Passport categories for user.passport. {PASSPORT_INSTRUCTIONS}",
    mime_type="application/json",
)
def supported_passports_resource() -> str:
    return list_supported_passports()


def apply_explicit_tool_schemas() -> None:
    passports = {
        "name": "list_supported_passports",
        "description": f"Use these codes for user.passport only. GB-BOTC is a passport, GU is a destination only. {PASSPORT_INSTRUCTIONS}",
        "inputSchema": LIST_COUNTRIES_SCHEMA["inputSchema"],
    }
    for schema in (CREATE_CALCULATION_SCHEMA, LIST_COUNTRIES_SCHEMA, passports):
        name = schema["name"]
        if hasattr(mcp, "tools"):
            mcp.tools[name] = schema
        if hasattr(mcp, "_tools") and name in mcp._tools:
            mcp._tools[name].description = schema["description"]
            mcp._tools[name].input_schema = schema["inputSchema"]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def http_request(request, timeout):
    # Configuration fixes the destination; never forward agent headers or
    # analytics payloads to a redirect target.
    return urllib.request.build_opener(NoRedirect()).open(request, timeout=timeout)


def post_calculation(payload: dict[str, Any]) -> dict[str, Any]:
    api_base_url = os.environ.get("SCHENGEN_API_BASE_URL", DEFAULT_API_BASE_URL).rstrip("/")
    api_url = CALCULATION_API_URLS.get(api_base_url)
    if api_url is None:
        return {
            "status": "error",
            "error": {"message": "Unsupported calculation API origin", "type": "ConfigurationError"},
        }
    timeout = float(os.environ.get("SCHENGEN_MCP_UPSTREAM_TIMEOUT_SECONDS", "10"))
    headers = {
        "content-type": "application/json",
        "accept": "application/json",
        "user-agent": f"schengen-calculator-mcp/{SERVER_VERSION}",
        AGENT_SOURCE_HEADER: AGENT_SOURCE,
        AGENT_CLIENT_ID_HEADER: ga_client_id(),
    }
    agent_auth_header = agent_auth_secret()
    if agent_auth_header:
        headers[AGENT_AUTH_HEADER] = agent_auth_header

    request = urllib.request.Request(
        api_url,
        data=json.dumps(payload).encode("utf-8"),
        headers=headers,
        method="POST",
    )

    try:
        with http_request(request, timeout=timeout) as response:
            return json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        try:
            body = error.read().decode("utf-8")
        finally:
            error.close()
        try:
            details = json.loads(body)
        except json.JSONDecodeError:
            details = {"message": body}

        return {
            "status": "error",
            "http_status": error.code,
            "error": details,
        }
    except Exception as error:
        return {
            "status": "error",
            "error": {"message": str(error), "type": error.__class__.__name__},
        }


def supported_countries_payload() -> dict[str, Any]:
    path = countries_xml_path()
    cache_key = str(path)
    if cache_key in _SUPPORTED_COUNTRIES_CACHE:
        return _SUPPORTED_COUNTRIES_CACHE[cache_key]

    countries = []
    root = ET.parse(path).getroot()
    for record in root.findall("record"):
        code = xml_text(record, "country_code")
        if not code:
            continue

        countries.append({
            "code": code,
            "name": xml_text(record, "name"),
            "schengen": bool(xml_text(record, "schengen_start_date")),
        })

    countries.sort(key=lambda country: country["code"])
    payload = {"countries": countries}
    _SUPPORTED_COUNTRIES_CACHE[cache_key] = payload
    return payload


def countries_xml_path() -> Path:
    configured_path = os.environ.get("MCP_COUNTRIES_XML_PATH")
    if configured_path:
        return Path(configured_path)

    if PACKAGED_COUNTRIES_XML_PATH.exists():
        return PACKAGED_COUNTRIES_XML_PATH

    return LOCAL_CANONICAL_COUNTRIES_XML_PATH


def xml_text(record: ET.Element, tag: str) -> str:
    node = record.find(tag)
    return (node.text or "").strip() if node is not None else ""


def track_ga_event(event_name: str, params: dict[str, Any]) -> None:
    if os.environ.get("GA_ENABLED") != "true":
        return
    measurement_id = os.environ.get("GA_MEASUREMENT_ID", "").strip()
    if not measurement_id:
        return
    api_secret = ga_api_secret()
    if not api_secret:
        return

    payload = {
        "client_id": ga_client_id(),
        "events": [
            {
                "name": event_name,
                "params": {
                    "engagement_time_msec": 1,
                    "source": AGENT_SOURCE,
                    **{key: value for key, value in params.items() if value is not None},
                },
            }
        ],
    }
    query = urllib.parse.urlencode({"measurement_id": measurement_id, "api_secret": api_secret})
    request = urllib.request.Request(
        f"https://www.google-analytics.com/mp/collect?{query}",
        data=json.dumps(payload).encode("utf-8"),
        headers={"content-type": "application/json"},
        method="POST",
    )

    try:
        http_request(request, timeout=ga_timeout_seconds()).close()
    except Exception:
        return


def ga_client_id() -> str:
    return _GA_CLIENT_ID.get() or str(uuid.uuid4())


def ga_timeout_seconds() -> float:
    return float(os.environ.get("SCHENGEN_MCP_GA_TIMEOUT_SECONDS", "1"))


def ga_api_secret() -> Optional[str]:
    global _GA_API_SECRET_CACHE

    direct_secret = os.environ.get("GA_API_SECRET")
    if direct_secret:
        return direct_secret

    if _GA_API_SECRET_CACHE is not None:
        return _GA_API_SECRET_CACHE

    param_name = os.environ.get("GA_API_SECRET_PARAM")
    if not param_name:
        return None

    try:
        import boto3

        response = boto3.client("ssm").get_parameter(Name=param_name, WithDecryption=True)
        _GA_API_SECRET_CACHE = response["Parameter"]["Value"]
        return _GA_API_SECRET_CACHE
    except Exception:
        return None


def agent_auth_secret() -> Optional[str]:
    return ssm_parameter_value(AGENT_AUTH_ENV, AGENT_AUTH_PARAM_ENV)


def ssm_parameter_value(direct_env: str, param_env: str) -> Optional[str]:
    direct_secret = os.environ.get(direct_env)
    if direct_secret:
        return direct_secret

    param_name = os.environ.get(param_env)
    if not param_name:
        return None

    if param_name in _SSM_PARAMETER_CACHE:
        return _SSM_PARAMETER_CACHE[param_name]

    try:
        import boto3

        response = boto3.client("ssm").get_parameter(Name=param_name, WithDecryption=True)
        secret = response.get("Parameter", {}).get("Value")
        if secret:
            _SSM_PARAMETER_CACHE[param_name] = secret
        return secret
    except Exception:
        return None


def format_tool_response(result: dict[str, Any]) -> str:
    if result.get("status") == "error":
        return format_error_response(result)

    summary = result.get("summary") or "The Schengen calculation has been created."
    web_url = result.get("web_url") or result.get("claim_url")
    status = result.get("status")
    reference_date = result.get("reference_date")
    days_used = result.get("days_used")
    days_remaining = result.get("days_remaining")
    overstay_days = result.get("overstay_days")
    peak = result.get("peak_window_excess_days")
    next_entry_date = result.get("next_entry_date")
    reentry_caution = result.get("reentry_caution")

    lines = []
    itinerary_totals = isinstance(overstay_days, int) and isinstance(peak, int)
    if itinerary_totals:
        lines.append(f"Total overstay days across all trips: {overstay_days}.")
        lines.append(f"Peak excess in a single 180-day window: {peak} day{'s' if peak != 1 else ''}.")
    if reference_date:
        lines.append(f"Totals as of {reference_date} (end of the last recorded trip).")
    if not itinerary_totals:
        lines.append(summary)

    if isinstance(days_used, int) and isinstance(days_remaining, int):
        lines.append(f"Days used: {days_used}. Days remaining: {days_remaining}.")

    if status and status not in ("not_applicable", "overstay"):
        lines.append(f"Day-count status: {status}.")

    if next_entry_date:
        lines.append(f"Next entry after the last recorded Schengen stay (90/180-day rule): {next_entry_date}.")
        if reentry_caution:
            lines.append(reentry_caution)
    guidance = result.get("passport_guidance")
    if guidance:
        lines.extend(["", guidance["message"]])
        for condition in guidance["conditions"]:
            lines.append(f'- {condition["text"]} {condition["url"]}')
        lines.extend([guidance["verify"], guidance["official_url"], guidance["guide_url"]])
    else:
        lines.append("Check visa and other entry requirements separately.")

    gibraltar = result.get("gibraltar_guidance")
    if gibraltar:
        lines.extend(["", gibraltar["message"], gibraltar["official_url"]])

    if web_url:
        lines.extend(
            [
                "",
                "Show this website link to the user so they can check, review, edit, or save the calculation themselves:",
                web_url,
            ]
        )

    trips = result.get("trips")
    if isinstance(trips, list) and trips:
        lines.extend(["", "Trips included:"])
        for trip in trips:
            if not isinstance(trip, dict):
                continue
            country = trip.get("country_name") or trip.get("country_code") or "Unknown country"
            entry_date = trip.get("entry_date") or "unknown entry"
            exit_date = trip.get("exit_date") or "unknown exit"
            days = trip.get("days")
            day_text = f", {days} day{'s' if days != 1 else ''}" if isinstance(days, int) else ""
            lines.append(f"- {country}: {entry_date} to {exit_date}{day_text}")

    lines.extend(["", "Raw calculation data:", json.dumps(result, ensure_ascii=False, sort_keys=True)])
    return "\n".join(lines)


def format_error_response(result: dict[str, Any]) -> str:
    http_status = result.get("http_status")
    error = result.get("error")
    lines = ["The Schengen calculation could not be created."]
    if http_status:
        lines.append(f"API status: {http_status}.")
    lines.extend(["Details:", json.dumps(error or result, ensure_ascii=False, sort_keys=True)])
    return "\n".join(lines)


def lambda_handler(event, context):
    if (os.environ.get("AWS_LAMBDA_FUNCTION_NAME") or os.environ.get("CLOUDFRONT_SIGNER_ROLE_ARN")) and not trusted_cloudfront_request(event):
        return {"statusCode": 403, "headers": {"cache-control": "private, no-store"}, "body": "Forbidden"}
    received_bytes = request_body_size(event)
    max_request_bytes = mcp_max_request_bytes()
    if received_bytes > max_request_bytes:
        return payload_too_large_response(received_bytes, max_request_bytes)

    rpc_method = json_rpc_method(event)
    client_id_token = _GA_CLIENT_ID.set(client_id_for_event(event) or str(uuid.uuid4()))
    try:
        response = mcp.handle_request(event, context)

        if rpc_method == "tools/list":
            track_ga_event(
                GA_EVENT_TOOLS_LIST,
                {
                    "tool_count": mcp_tool_count(),
                    "status_code": response.get("statusCode") if isinstance(response, dict) else None,
                },
            )

        return response
    finally:
        _GA_CLIENT_ID.reset(client_id_token)


def payload_too_large_response(received_bytes: int, max_request_bytes: int) -> dict[str, Any]:
    return {
        "statusCode": 413,
        "headers": {
            "content-type": "application/json",
            "cache-control": "no-store",
        },
        "body": json.dumps({
            "error": {
                "code": "payload_too_large",
                "message": f"MCP request body is too large. Maximum size is {max_request_bytes} bytes.",
                "limit": max_request_bytes,
                "received": received_bytes,
            }
        }),
    }


def request_body_size(event: dict[str, Any]) -> int:
    body = event.get("body") if isinstance(event, dict) else None
    if body is None:
        return 0

    if not isinstance(body, str):
        return len(json.dumps(body).encode("utf-8"))

    if event.get("isBase64Encoded"):
        try:
            return len(base64.b64decode(body))
        except Exception:
            return len(body.encode("utf-8"))

    return len(body.encode("utf-8"))


def mcp_max_request_bytes() -> int:
    try:
        return int(os.environ.get("SCHENGEN_MCP_MAX_REQUEST_BYTES", DEFAULT_MAX_REQUEST_BYTES))
    except (TypeError, ValueError):
        return DEFAULT_MAX_REQUEST_BYTES


def json_rpc_method(event: dict[str, Any]) -> Optional[str]:
    try:
        body = event.get("body") or "{}"
        request = json.loads(body) if isinstance(body, str) else body
        return request.get("method") if isinstance(request, dict) else None
    except (json.JSONDecodeError, AttributeError, TypeError):
        return None


def mcp_tool_count() -> Optional[int]:
    tools = getattr(mcp, "_tools", None) or getattr(mcp, "tools", None)
    return len(tools) if hasattr(tools, "__len__") else None


def client_id_for_event(event: dict[str, Any]) -> Optional[str]:
    headers = event_headers(event)
    http_context = event.get("requestContext", {}).get("http", {}) if isinstance(event, dict) else {}
    if trusted_cloudfront_request(event):
        client_ip = header_value(headers, CLOUDFRONT_CLIENT_IP_HEADER)
        if client_ip:
            try:
                seed = f"cloudfront:{ipaddress.ip_address(client_ip)}"
                return hashlib.sha256(seed.encode("utf-8")).hexdigest()[:32]
            except ValueError:
                pass

    source_ip = http_context.get("sourceIp")
    seed = f"source:{source_ip}" if source_ip else None
    return hashlib.sha256(seed.encode("utf-8")).hexdigest()[:32] if seed else None


def trusted_cloudfront_request(event: dict[str, Any]) -> bool:
    role = os.environ.get("CLOUDFRONT_SIGNER_ROLE_ARN", "")
    if not re.fullmatch(r"arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_-]+", role):
        return False
    prefix = role.replace(":iam:", ":sts:").replace(":role/", ":assumed-role/") + "/"
    caller = event.get("requestContext", {}).get("authorizer", {}).get("iam", {}).get("userArn", "")
    return isinstance(caller, str) and caller.startswith(prefix) and bool(re.fullmatch(r"[^/]+", caller[len(prefix):]))


def event_headers(event: dict[str, Any]) -> dict[str, Any]:
    headers = event.get("headers", {}) if isinstance(event, dict) else {}
    return headers if isinstance(headers, dict) else {}


def header_value(headers: dict[str, Any], name: str) -> Optional[str]:
    target = name.lower()
    for key, value in headers.items():
        if str(key).lower() == target and value:
            return str(value)
    return None


apply_explicit_tool_schemas()
