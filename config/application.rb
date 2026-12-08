require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Blog
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.0

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    # Also ignore engine stub directories to prevent autoloading issues.
    config.autoload_lib(ignore: %w[assets tasks comfortable_mexican_sofa comfy_blog generators])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # Display all times in NZ. Storage stays UTC (active_record.default_timezone
    # defaults to :utc), so no data change — only presentation shifts.
    config.time_zone = "Pacific/Auckland"
    # config.eager_load_paths << Rails.root.join("extras")

    # Load CMS and Blog locales
    config.i18n.load_path += Dir[Rails.root.join('config', 'locales', 'comfy', '*.yml')]
    config.i18n.load_path += Dir[Rails.root.join('config', 'locales', 'comfy_blog', '*.yml')]
    
    # In an initializer or environment file (e.g., config/initializers/active_storage_digest.rb)
    config.active_storage.variant_integrity_check = false
    # How long a browser may reuse an image redirect (and its signed S3 link) before
    # asking again; the default 5 minutes made return visits re-fetch every image.
    config.active_storage.service_urls_expire_in = 1.day
  end
end
