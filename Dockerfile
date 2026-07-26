# syntax=docker/dockerfile:1
#
# Production image for the campaign donation page (DECISIONS.md D-12).
#
# `rails new` ran with --skip-docker, so this file is hand-written rather than
# generated. Two things about it are specific to this app and are the reasons it
# is not the stock Rails Dockerfile:
#
#   1. The build stage needs **Ruby and Node**. `vite_rails` hooks `vite:build`
#      into `assets:precompile` (D-01), so a Ruby-only build image fails at the
#      asset step with "vite executable not found". Node is installed from the
#      official tarball rather than from Debian, so the version is pinned here
#      and matches CI.
#   2. `mysql2` links against the MySQL client library, so the build stage needs
#      the -dev package and the **final stage needs the shared library at
#      runtime** — a final image without it boots as far as the first query and
#      then dies with "libmariadb.so.3: cannot open shared object file".
#
# The image is built for linux/amd64; see the builder block in config/deploy.yml
# for why that is stated explicitly rather than left to the host's default.

ARG RUBY_VERSION=4.0.6
ARG NODE_VERSION=22.20.0

# ---------------------------------------------------------------------------
# Base — shared by the build and final stages, so they cannot drift apart.
# ---------------------------------------------------------------------------
FROM docker.io/library/ruby:$RUBY_VERSION-slim-trixie AS base

WORKDIR /rails

# Runtime packages only. `libmariadb3` is the shared library mysql2 loads;
# `default-mysql-client` is the CLI, kept because a demo box is a box someone
# will want to open a shell on. `libvips` backs image_processing.
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
      curl \
      default-mysql-client \
      libmariadb3 \
      libjemalloc2 \
      libvips \
      && \
    rm -rf /var/lib/apt/lists/* /var/log/*

ENV RAILS_ENV=production \
    BUNDLE_DEPLOYMENT=1 \
    BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_WITHOUT=development:test

# ---------------------------------------------------------------------------
# Build — compiles native gems and builds the Vite bundle. Nothing from this
# stage's toolchain reaches the final image.
# ---------------------------------------------------------------------------
FROM base AS build

ARG NODE_VERSION
ARG YARN_VERSION=1.22.22

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
      build-essential \
      default-libmysqlclient-dev \
      git \
      pkg-config \
      xz-utils \
      && \
    rm -rf /var/lib/apt/lists/*

# Node from nodejs.org rather than apt: Debian's node lags, and this keeps the
# version pinned next to the one CI uses. TARGETARCH is set by BuildKit, so the
# same Dockerfile still works if someone builds a native arm64 image for
# testing — it is the deploy that is pinned to amd64, not the file.
ARG TARGETARCH
RUN case "$TARGETARCH" in \
      amd64) NODE_ARCH=x64 ;; \
      arm64) NODE_ARCH=arm64 ;; \
      *) echo "unsupported TARGETARCH: $TARGETARCH" >&2; exit 1 ;; \
    esac && \
    curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz" \
      | tar -xJ -C /usr/local --strip-components=1 --no-same-owner \
        --exclude CHANGELOG.md --exclude LICENSE --exclude README.md && \
    npm install -g "yarn@${YARN_VERSION}" && \
    node --version && yarn --version

# Gems first, so a change to application code does not re-resolve the bundle.
COPY Gemfile Gemfile.lock ./
RUN bundle install && \
    rm -rf ~/.bundle "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile --gemfile

# Then JS dependencies, for the same reason.
COPY package.json yarn.lock ./
RUN yarn install --frozen-lockfile

COPY . .

RUN bundle exec bootsnap precompile app/ lib/

# Builds public/assets (Propshaft) and public/vite (vite_rails, via the
# assets:precompile enhancement). SECRET_KEY_BASE_DUMMY lets the production
# environment boot far enough to precompile without the real credentials.
RUN SECRET_KEY_BASE_DUMMY=1 bundle exec rails assets:precompile && \
    rm -rf node_modules

# ---------------------------------------------------------------------------
# Final — runtime only. No compiler, no headers, no node, no node_modules.
# ---------------------------------------------------------------------------
FROM base

COPY --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --from=build /rails /rails

# Non-root. `storage/` is an Active Storage volume mounted by Kamal (D-12) and
# `db/` is chowned because `db:prepare` writes nothing but Rails touches the
# directory; log/ and tmp/ are written on every request.
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash && \
    mkdir -p storage tmp/pids tmp/cache && \
    chown -R rails:rails db log storage tmp
USER 1000:1000

ENV LD_PRELOAD=libjemalloc.so.2 \
    RUBY_YJIT_ENABLE=1

# Runs db:prepare and db:seed for the web command only (D-12); see the script.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

EXPOSE 3000
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
