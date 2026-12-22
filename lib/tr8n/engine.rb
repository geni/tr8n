module Tr8n
  class Engine < ::Rails::Engine
    isolate_namespace Tr8n
    config.autoload_paths << root.join('lib')

    def self.mount_point(route_set=nil)
      return nil unless defined?(Rails) && Rails.application
      @mount_point ||=  begin
        route_set ||= Rails.application.routes
        path        = nil

        route_set.routes.each do |route|
          break if path
          next unless route.app.app.is_a?(Class) && route.app.app < Rails::Engine
          if route.app.app == self
            path = route.path.spec.to_s
          elsif route.app.app.respond_to?(:routes)
            path = mount_point(route.app.app.routes)
          end
        end

        path.gsub(/\([^)]*\)/, '').chomp('/') if path
      end
    end

    #
    # initializer blocks are excecuted during boot (order can vary)
    #
    initializer 'tr8n.load_core_extensions' do |app|
      Dir["#{Engine.root}/lib/core_ext/**/*.rb"].each do |file|
        require file
      end
    end

    #
    # to_prepare blocks are executed after all classes are loaded
    #
    config.to_prepare do
      ::ApplicationController.include Tr8n::Concerns::ControllerMethods

      # Lets a cached record the Rails 2.3 app wrote be read here instead of raising, being
      # thrown away and rewritten on every read.  See lib/tr8n/active_dumper.rb for what that
      # costs and why ._load has to build the record with .instantiate.
      #
      # The same list the 2.3 branch walks in its init.rb, so the two apps install the dumper on
      # the same classes.  It has to be installed here rather than from an initializer or on a
      # base class: these models inherit the *host app's* ApplicationRecord -- `class
      # Tr8n::TranslationSource < ApplicationRecord` is a compact definition, so Tr8n is not in
      # the lexical scope and the constant resolves to ::ApplicationRecord, not to
      # Tr8n::ApplicationRecord -- and a reloaded class in development is a new object that would
      # otherwise lose the extend.
      Tr8n::Config.models.each {|model| model.extend(Tr8n::ActiveDumper) }

      WillFilter.configure do |config|
        config.table_name_prefix = 'wf' unless Rails.env.test?
      end
    end

  end # class Engine
end # module Tr8n
