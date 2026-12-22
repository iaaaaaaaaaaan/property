require "digest"

module WarmCold
  # Two requests are the same write when they run the same action, change the same tables and send the same kind of parameters.
  module Write
    module_function

    def claim(env, status, trace)
      params = env.values_at("action_dispatch.request.request_parameters", "action_dispatch.request.query_parameters")
      Digest::MD5.hexdigest([ Browser.endpoint(env), status, trace.writes.sort, shape(params) ].inspect)
    end

    def shape(value)
      case value
      when Hash then value.to_h.map { |name, inner| [ name.to_s, shape(inner) ] }.sort_by(&:first)
      when Array then value.map { |inner| shape(inner) }.uniq
      else value.blank? ? 0 : 1
      end
    end
  end
end
