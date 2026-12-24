# What the router and the controllers under app/controllers/admin say exists,
# for the guards of the request matrix.
module AuthorizationMatrix
  module Inventory
    module_function

    def eager_load
      Rails.autoloaders.main.eager_load_dir(Rails.root.join('app/controllers/admin').to_s)
    end

    def routes
      Rails.application.routes.routes.select { |route| route.defaults[:controller].to_s.start_with?('admin/') }
    end

    # Every routed "admin/controller#action".
    def routed_actions
      routes.map { |route| "#{route.defaults[:controller]}##{route.defaults[:action]}" }.uniq.sort
    end

    def controller_class(controller)
      "#{controller.camelize}Controller".safe_constantize
    end

    def controllers
      eager_load
      # Only classes that are the constant they are named after: a controller
      # spec may have defined an anonymous subclass earlier in the same run,
      # and rspec names those after their parent.
      Admin::ApplicationController.descendants.select { |klass| klass.name&.safe_constantize == klass }.sort_by(&:name)
    end

    # A routed action answers when the controller has the method (its own or
    # an inherited one) or a template Rails renders without one.
    def action?(key)
      controller, action = key.split('#')
      klass = controller_class(controller)
      return false unless klass

      klass.action_methods.include?(action) || klass.new.lookup_context.exists?(action, klass._prefixes)
    end

    def routed_without_action
      routed_actions.reject { |key| action?(key) }
    end

    # Public methods a controller adds below ApplicationController. The
    # inherited ApplicationController#index only counts where a controller
    # defines its own.
    def own_actions(klass)
      chain = klass.ancestors.take_while { |ancestor| ancestor != ::ApplicationController }.grep(Class)
      overridden = chain.flat_map { |ancestor| ancestor.public_instance_methods(false).map(&:to_s) }
      (klass.action_methods.to_a - ::ApplicationController.action_methods.to_a) |
        (klass.action_methods.to_a & overridden)
    end

    def defined_without_route
      routed = routed_actions
      controllers.flat_map do |klass|
        own_actions(klass).map { |action| "#{klass.controller_path}##{action}" }
      end.uniq.sort - routed
    end

    # Declarations that switch off a controller's authorization check, as
    # "file: declaration" lines.
    def skip_declarations(pattern)
      Rails.root.glob('app/controllers/admin/**/*.rb').sort.flat_map do |file|
        file.readlines.map(&:strip).grep(pattern).map { |line| "#{file.basename}: #{line}" }
      end
    end

    # A path for a route with every dynamic segment filled with `id`.
    def path_for(key, id)
      controller, action = key.split('#')
      route = routes.find { |r| r.defaults[:controller] == controller && r.defaults[:action] == action }
      route.path.spec.to_s.sub('(.:format)', '').gsub(/:\w+/, id.to_s)
    end

    def verb_for(key)
      controller, action = key.split('#')
      route = routes.find { |r| r.defaults[:controller] == controller && r.defaults[:action] == action }
      route.verb.split('|').first.downcase.to_sym
    end
  end
end
