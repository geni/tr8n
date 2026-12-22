module Tr8n
  class ApplicationRecord < ActiveRecord::Base
    self.abstract_class = true

    # NOTE: nothing inherits this.  Every tr8n model is `class Tr8n::Thing < ApplicationRecord`,
    # a compact definition, so Tr8n is not in the lexical scope and that constant resolves to the
    # **host app's** ::ApplicationRecord -- which is deliberate on Geni, where it is what carries
    # the Rails 2.3 / Rails 8 compatibility shims.  Do not "fix" a model to inherit this one
    # without checking what it loses; `module Tr8n ... end` around a model definition would
    # silently reroute it here.
    #
    # It used to `extend Tr8n::ActiveDumper` as well, which did nothing for the same reason.  The
    # engine installs that on Tr8n::Config.models instead.

    self.table_name_prefix = 'tr8n_'
  end
end
