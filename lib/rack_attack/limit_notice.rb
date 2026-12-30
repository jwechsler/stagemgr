module RackAttack
  # Notes an address that passes a measured limit, for the report email
  # (NoticeLog), once per limit and period. Rack::Attack announces every
  # request over a limit; only the first of them is noted.
  module LimitNotice
    KIND = 'rate-limits'.freeze
    RULES = %w[scanner/ip stripe-webhook/ip].freeze

    def self.record(request, refused:)
      rule = request.env['rack.attack.matched']
      match = request.env['rack.attack.match_data'] || {}
      return unless RULES.include?(rule) && match[:count] == match[:limit].to_i + 1

      details = { rule: rule, ip: request.ip, limit: match[:limit], period: match[:period].to_i }
      unless refused
        Rails.logger.warn("[rack-attack] over limit, not refused matched=#{rule} ip=#{request.ip} " \
                          "limit=#{details[:limit]} period=#{details[:period]}")
      end
      NoticeLog.write(KIND, details.merge(refused: refused))
    end
  end
end
