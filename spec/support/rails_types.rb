# frozen_string_literal: true

# `infer_spec_type_from_file_location!` knows about spec/models, spec/requests,
# spec/system and spec/jobs, but not about the plain-Ruby directories Phase 2
# adds. Without a Rails type those specs run *outside* the transactional
# fixture wrapper, so every row they create would leak into the next example.
#
# `:model` is the right type for both: it brings the transaction and nothing
# these specs would have to work around.
RSpec.configure do |config|
  config.define_derived_metadata(file_path: %r{/spec/(services|values)/}) do |metadata|
    metadata[:type] ||= :model
  end
end
