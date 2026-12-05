require 'uri'

# What a request says about who sent it, kept on the event so an odd burst of
# traffic can be traced afterwards (rake content_events:traffic_report).
# Request headers are recorded for both signed-in and anonymous traffic.
#
# The IP address is kept only for anonymous visitors, encrypted (see
# ContentEvent), and only when the encryption keys are configured.
class ContentEventRequestDetails
  def self.for(request, anonymous:)
    new(request, anonymous: anonymous).to_h
  end

  def initialize(request, anonymous:)
    @request = request
    @anonymous = anonymous
  end

  def to_h
    details = {
      user_agent: clean(@request.try(:user_agent), 300),
      accept_language: clean(@request.try(:get_header, 'HTTP_ACCEPT_LANGUAGE'), 100),
      referrer_host: referrer_host
    }
    details[:ip_address] = @request.try(:remote_ip) if @anonymous && ContentEvent.ip_address_storable?
    details
  end

  private

  def referrer_host
    referrer = @request.try(:referer).presence
    return unless referrer

    clean(URI.parse(referrer).host, 100)
  rescue URI::InvalidURIError
    nil
  end

  # Headers are attacker-controlled: keep them short, valid UTF-8, no NULs.
  def clean(value, length)
    value.to_s.dup.force_encoding(Encoding::UTF_8).scrub('').delete("\u0000").strip.first(length).presence
  end
end
