#!/bin/sh
# Builder stage
FROM public.ecr.aws/docker/library/ruby:4.0.9-slim AS builder
WORKDIR /app
ENV BUNDLE_WITHOUT="development:test"

RUN apt-get update -qq && \
    apt-get upgrade -y -qq && \
    apt-get install -y -qq build-essential libpq-dev

RUN bundle config --global frozen 1

COPY Gemfile Gemfile.lock /app/
RUN bundle install

# Final stage
FROM public.ecr.aws/docker/library/ruby:4.0.9-slim
WORKDIR /app

RUN apt-get update -qq && apt-get upgrade -y -qq

RUN apt-get install -y -qq curl bash ca-certificates libpq-dev xz-utils

# Install Node.js for asset compilation only (Terser needs a JS runtime)
ARG NODE_VERSION=24.22.2
RUN set -eux; \
    node_arch="$(dpkg --print-architecture)"; \
    case "$node_arch" in \
      amd64) node_arch="x64" ;; \
      arm64) node_arch="arm64" ;; \
      *) echo "Unsupported Node.js architecture: $node_arch" >&2; exit 1 ;; \
    esac; \
    node_dist="node-v${NODE_VERSION}-linux-${node_arch}"; \
    curl -fsSLO "https://nodejs.org/dist/v${NODE_VERSION}/${node_dist}.tar.xz"; \
    curl -fsSLO "https://nodejs.org/dist/v${NODE_VERSION}/SHASUMS256.txt"; \
    sha_line="$(grep " ${node_dist}.tar.xz$" SHASUMS256.txt)"; \
    printf '%s\n' "$sha_line" | sha256sum -c -; \
    tar -xJf "${node_dist}.tar.xz" -C /usr/local --strip-components=1; \
    rm "${node_dist}.tar.xz" SHASUMS256.txt; \
    node --version

COPY --from=builder /usr/local/bundle /usr/local/bundle
COPY . /app/
ENV RAILS_LOG_TO_STDOUT="1" \
    RAILS_SERVE_STATIC_FILES="true" \
    RAILS_ENV="production" \
    BUNDLE_WITHOUT="development:test"

# Generate static country data and sitemaps, then precompile assets.
RUN SECRET_KEY_BASE_DUMMY=1 bundle exec rails country_catalog:sitemaps assets:precompile
