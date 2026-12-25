module Makoto
  # 自分から話しかける門（#780・設計は #739）。
  class OutreachGateTest < TestCase
    NOW = Time.new(2026, 12, 24, 15, 0, 0, '+09:00')
    HOUR = 3600
    DAY = 86_400

    # 決まった番目の人を選ぶ乱数。
    FixedRandom = Struct.new(:value) do
      def rand(max)
        return value % max
      end
    end

    # ⚠ **`setup` メソッドではなくコールバックで開ける**（`TestCase` のコールバックが `/chat/enabled` を閉じる）。
    setup do
      @repository = ChatRepository.new(empty_db)
      config['/chat/enabled'] = true
      config['/chat/outreach/enabled'] = true
    end

    def gate(index = 0)
      return OutreachGate.new(repository: @repository, random: FixedRandom.new(index))
    end

    def status(id, account_id)
      return {'id' => id.to_s, 'account' => {'id' => account_id.to_s, 'acct' => "user#{account_id}"}}
    end

    def test_it_is_open_when_enabled
      assert_nil(gate.closed_reason(NOW))
    end

    # 🔴 **既定は閉じている**（当てただけでは話しかけ始めない）。⚠ 同梱の設定そのものを見る（手元の `config/local.yaml` に左右されない）。
    def test_the_shipped_defaults
      outreach = YAML.load_file(File.join(Environment.dir, 'config/application.yaml')).dig('chat', 'outreach')

      assert_false(outreach['enabled'])
      assert_equal({
        'try_per_day' => 3,
        'post_per_day' => 1,
        'account' => {'try_interval' => '1d', 'post_interval' => '7d'},
      }, outreach['limit'])
    end

    # ⚠ 返事ごと止めたとき（`/chat/enabled: false`）も閉じる。
    def test_it_is_closed_when_either_switch_is_off
      ['/chat/enabled', '/chat/outreach/enabled'].each do |key|
        config[key] = false

        assert_equal(:disabled, gate.closed_reason(NOW), key)
        config[key] = true
      end
    end

    # 🔴 **投稿にならなかった試行も数える。**
    def test_the_daily_try_limit
      2.times {|i| gate.record_try(status(i, i), NOW - HOUR)}

      assert_nil(gate.closed_reason(NOW))
      gate.record_try(status(9, 9), NOW - HOUR)

      assert_equal(:try_limit, gate.closed_reason(NOW))
      assert_nil(gate.closed_reason(NOW - HOUR + DAY))
    end

    def test_the_daily_post_limit
      gate.record_post(status(1, 1), NOW - HOUR)

      assert_equal(:post_limit, gate.closed_reason(NOW))
      assert_nil(gate.closed_reason(NOW - HOUR + DAY))
    end

    # ⚠ 普段の返事は、話しかける回数に数えない（逆も同じ）。
    def test_replies_are_counted_separately
      5.times {@repository.record('1', 'user1', :respond, NOW - 60)}

      assert_nil(gate.closed_reason(NOW))
      assert_equal('1', gate.pick([status(1, 1)], NOW)['id'])
      gate.record_try(status(1, 1), NOW)
      gate.record_post(status(1, 1), NOW)

      assert_equal(5, @repository.count(:respond, NOW - DAY))
    end

    # ⚠ **まず人を一様に選び、その人の最新の 1 件。**ID は桁数が違っても数として比べる。
    def test_it_picks_a_person_then_their_newest_post
      statuses = [status(9, 10), status(100, 10), status(20, 10), status(4, 11)]

      assert_equal('100', gate(0).pick(statuses, NOW)['id'])
      assert_equal('4', gate(1).pick(statuses, NOW)['id'])
      assert_nil(gate.pick([], NOW))
    end

    # 🔴 **同じ人には、試行は 1 日に 1 回。**
    def test_a_tried_person_rests_for_a_day
      gate.record_try(status(1, 10), NOW)

      assert_nil(gate.pick([status(2, 10)], NOW + DAY - 60))
      assert_equal('3', gate.pick([status(2, 10), status(3, 11)], NOW + HOUR)['id'])
      assert_equal('2', gate.pick([status(2, 10)], NOW + DAY)['id'])
    end

    # 🔴 **同じ人には、投稿は 1 週間に 1 回。**
    def test_a_posted_person_rests_for_a_week
      gate.record_post(status(1, 10), NOW)

      assert_nil(gate.pick([status(2, 10)], NOW + (7 * DAY) - 60))
      assert_equal('2', gate.pick([status(2, 10)], NOW + (7 * DAY))['id'])
    end

    # 🔴 **一度試した投稿は、間隔が過ぎても、作り直した門（再起動）でも選ばない。**
    def test_a_tried_status_is_never_picked_again
      gate.record_try(status(1, 10), NOW - (30 * DAY))

      assert_nil(gate.pick([status(1, 10)], NOW))
      assert_equal('2', gate.pick([status(1, 10), status(2, 10)], NOW)['id'])
    end

    def test_bad_settings_are_config_errors
      config['/chat/outreach/limit/try_per_day'] = 0

      assert_raise(Ginseng::ConfigError) {gate.closed_reason(NOW)}
      config['/chat/outreach/limit/account/try_interval'] = 'x'

      assert_raise(Ginseng::ConfigError) {gate.pick([status(1, 10)], NOW)}
    end
  end
end
