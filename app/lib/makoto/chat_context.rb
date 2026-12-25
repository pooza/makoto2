module Makoto
  # 返事を作る前に Mastodon から引くもの（祖先と自分の ID・#818）。`ChatResponder` に混ぜる。
  #
  # 🔴 **短く待ち、実際の時間でも締め切る**（→ `ChatLookup`）。⚠⚠ 返事のスレッドは 1 本なので、既定の待ち（30 秒）のままだと、
  # 応答しない相手に 1 回 60.2 秒（2026-12-25 実測・`Net::HTTP` のやり直しを含む）待ち、後ろのメンションまで詰まっていた。
  # 🔴 **投稿の口（`service`）とは別に持つ** — 投稿は、これまでどおり長く待って再送する（待ちを縮めると、出せたはずの返事を捨てる）。
  #
  # ⚠ **引けなくても `/chat/lookup/backoff` は掛けない** — 次の 1 通は別の会話で、文脈なしで答えるほうが損が大きい。
  module ChatContext
    include ChatLookup

    ANCESTORS_DEADLINE = 'thread: deadline'.freeze
    OWN_ID_DEADLINE = 'own id: deadline'.freeze

    private

    # ⚠ **引けなければ空**（その 1 通だけで答える・2026-12-25 #818 でもそのまま）。見送ると、話しかけた人には黙ったように見える。
    def ancestors(status)
      return [] unless status['in_reply_to_id']
      return within_deadline(ANCESTORS_DEADLINE) {lookup_service.status_ancestors(status['id'])}
    rescue Ginseng::GatewayError, Ginseng::AuthError => e
      logger.warn(chat: 'thread', message: 'ancestors unavailable', status_id: status['id'],
        error_class: e.class.name, reason: e.message == ANCESTORS_DEADLINE ? e.message : nil)
      return []
    end

    # ⚠ 引けなければ例外（自分の投稿を見分けられないので返せない → `ChatResponder#handle_safely`）。引けたら覚える。
    def own_id
      return @own_id ||= within_deadline(OWN_ID_DEADLINE) {lookup_service.account['id'].to_s}
    end

    def lookup_service
      return @lookup_service ||= MastodonService.new.tap {|service| quick(service.http)}
    end
  end
end
