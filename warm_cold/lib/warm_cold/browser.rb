require "rack/mock"

module WarmCold
  # A person or client: cookies, authorization headers, and a pending Warden login (sign_in from Devise).
  Viewer = Struct.new(:headers, :login) do
    def self.anonymous = new({}, [])
    def kind = self == Viewer.anonymous ? "signed out" : "signed in"
  end

  Response = Struct.new(:status, :body, :headers, :env, :trace) do
    def ok? = status == 200
    def endpoint = Browser.endpoint(env)
    def not_modified? = status == 304
    def text = ok? ? body : "HTTP #{status}"
    def validators = { "HTTP_IF_NONE_MATCH" => headers["etag"], "HTTP_IF_MODIFIED_SINCE" => headers["last-modified"] }.compact
  end

  # A request as the test sent it, so that it can be sent again.
  Request = Struct.new(:env, :input, :login) do
    def self.capture(env)
      if env["rack.input"]
        input = env["rack.input"].read.to_s
        env["rack.input"] = StringIO.new(input)
      end
      strings = env.select { |name, value| value.is_a?(String) && name.match?(/\A[A-Z]/) }.transform_values(&:dup)
      strings, input = as_get(strings, input), "" if strings["HTTP_X_HTTP_METHOD_OVERRIDE"] == "GET"
      new(strings.merge("rack.url_scheme" => env["rack.url_scheme"] || "http"), input, Browser.pending_logins.dup)
    end

    # Rails tests send get(..., params:, as: :json) as a POST that asks to be treated as a GET. Clients send a query string.
    def self.as_get(env, input)
      params = JSON.parse(input.presence || "{}")
      query = [ env["QUERY_STRING"], (params.to_query if params.is_a?(Hash)) ].compact_blank.join("&")
      env.except("HTTP_X_HTTP_METHOD_OVERRIDE", "CONTENT_TYPE", "CONTENT_LENGTH").merge("REQUEST_METHOD" => "GET", "QUERY_STRING" => query)
    end

    def read? = %w[ GET HEAD OPTIONS ].include?(env["REQUEST_METHOD"])

    # Test clients send some headers empty, a cookie above all.
    def viewer = Viewer.new(env.select { |name, value| name.start_with?("HTTP_") && !value.empty? && !Page::CLIENT.include?(name) && !IMPERSONAL.include?(name) }, login)

    def replay = Browser.call(Rack::MockRequest.env_for("/", input: input.to_s).merge(env), login)
  end

  # Headers that say nothing about who is asking.
  IMPERSONAL = %w[ HTTP_VERSION HTTP_REFERER HTTP_ORIGIN HTTP_ACCEPT_ENCODING HTTP_CACHE_CONTROL HTTP_CONNECTION ]

  module Browser
    TEXT = %r{\A(text/|application/(json|xml|xhtml|javascript|\w[\w.+-]*\+(json|xml)))}

    class << self
      attr_accessor :app

      def get(url, viewer, client: {}, validators: {})
        call(Rack::MockRequest.env_for(url).merge(client, viewer.headers, validators), viewer.login)
      end

      def call(env, login)
        pending_logins.replace(login)
        (status, headers, body), trace = Trace.watch do
          app.call(env)
        rescue World::HARMLESS => error
          [ ActionDispatch::ExceptionWrapper.status_code_for_exception(error.class.name), {}, [] ]
        end
        headers = headers.to_h.transform_keys(&:downcase)
        Response.new(status, headers["content-type"].to_s.match?(TEXT) ? Diff.tidy(read(body)) : "", headers, env, trace)
      ensure
        body.close if body.respond_to?(:close)
      end

      # Warden runs a test's sign_in on the next request, whichever that is. A replay must not use it up.
      def pending_logins = defined?(::Warden) && ::Warden.respond_to?(:_on_next_request) ? ::Warden._on_next_request : []

      def endpoint(env)
        controller = env["action_controller.instance"]
        controller ? "#{controller.class}##{controller.action_name}" : env["PATH_INFO"]
      end

      private
        def read(body) = body.respond_to?(:each) ? (+"").tap { |text| body.each { |part| text << part.to_s.b } } : ""
    end
  end
end
