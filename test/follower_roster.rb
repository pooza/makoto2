module Makoto
  class FollowerRosterTest < TestCase
    def setup
      @now = Time.new(2026, 11, 8, 12, 0, 0, '+09:00')
      @calls = 0
      @list = ['1', '2']
    end

    def roster(fetcher: nil)
      return FollowerRoster.new(
        fetcher: fetcher || -> {(@calls += 1) && @list},
        clock: -> {@now},
      )
    end

    def test_include
      subject = roster

      assert_true(subject.include?('1'))
      assert_true(subject.include?(2))
      assert_false(subject.include?('3'))
      assert_equal(1, @calls)
    end

    # ⚠ **フォローを外したことは、引き直しで拾う**（`/chat/followers/refresh`）。
    def test_refresh_after_the_interval
      subject = roster
      subject.include?('1')
      @list = ['2']
      @now += 60

      assert_true(subject.include?('1'))
      @now += 3600

      assert_false(subject.include?('1'))
      assert_equal(2, @calls)
    end

    # 🔴 **一度も引けていなければ例外**（空の一覧で「フォロワーでない」と答えない）。
    def test_never_loaded_raises
      subject = roster(fetcher: -> {raise Ginseng::GatewayError, 'down'})

      assert_raise(Ginseng::GatewayError) {subject.include?('1')}
    end

    # ⚠ **引き直しに失敗したら、前の一覧を使い続ける。**
    def test_keeps_the_old_list_when_a_refresh_fails
      fail_now = false
      subject = roster(fetcher: -> {fail_now ? raise(Ginseng::GatewayError, 'down') : @list})
      subject.include?('1')
      fail_now = true
      @now += 7200

      assert_true(subject.include?('1'))
    end

    # 🔴 **話しかける側は、古すぎる一覧を信じない**（#839）。⚠ 返事の側（`include?`）は前の一覧を使い続ける。
    def test_an_outdated_list_is_not_used_to_reach_out
      FileUtils.rm_f(Heartbeat.path)
      fail_now = false
      subject = roster(fetcher: -> {fail_now ? raise(Ginseng::GatewayError, 'down') : @list})

      assert_true(subject.include_recent?('1'))
      fail_now = true
      @now += 7200

      assert_true(subject.include_recent?('1'))
      @now += 3601

      assert_nil(Heartbeat.followers_outdated_since)
      assert_raise(Ginseng::GatewayError) {subject.include_recent?('1')}
      # 🔴 **黙ってやめない**（→ `makoto status`）。
      assert_not_nil(Heartbeat.followers_outdated_since)
      assert_true(subject.include?('1'))
      fail_now = false
      @now += 3600

      assert_true(subject.include_recent?('1'))
      assert_nil(Heartbeat.followers_outdated_since)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end

    # 🔴 **一度も引けていないとき、候補の数だけ続けて引き直さない**（#839）。⚠ 返事の側は毎回引き直す。
    def test_it_does_not_refetch_for_every_candidate
      calls = 0
      subject = roster(fetcher: lambda {
        calls += 1
        raise Ginseng::GatewayError, 'down'
      })

      5.times {assert_raise(Ginseng::GatewayError) {subject.include_recent?('1')}}

      assert_equal(1, calls)
      assert_raise(Ginseng::GatewayError) {subject.include?('1')}
      assert_equal(2, calls)
      @now += 61

      assert_raise(Ginseng::GatewayError) {subject.include_recent?('1')}
      assert_equal(3, calls)
    end

    # ⚠ **2 本のスレッドが同時に来ても、引くのは 1 回**（#839）。
    def test_waiting_threads_do_not_refetch
      gate = Thread::Queue.new
      calls = 0
      subject = roster(fetcher: lambda {
        calls += 1
        gate.pop
        @list
      })
      threads = Array.new(2) {Thread.new {subject.include?('1')}}
      Thread.pass until threads.all? {|thread| thread.status == 'sleep'}
      2.times {gate.push(true)}

      assert_equal([true, true], threads.map(&:value))
      assert_equal(1, calls)
    end

    # 🔴 **フォローの通知ですぐ足す。**⚠ 一度も引けていなければ何もしない。
    def test_add
      subject = roster
      subject.add('9')
      subject.refresh
      subject.add('9')

      assert_true(subject.include?('9'))
      assert_equal(3, subject.size)
    end

    # 🔴 **引き直しの最中に来たフォローを、差し替えで消さない**（v1.0.0 のリリース前レビュー）。
    def test_a_follow_during_refresh_is_kept
      subject = nil
      subject = roster(fetcher: -> {subject.add('9') && ['1', '2']})
      subject.refresh

      assert_true(subject.include?('9'))
      assert_equal(3, subject.size)
    end

    # ⚠ **重なった引き直しは 1 本ずつ**（PR #618 の Codex の P2）。両方とも引けた扱いになる。
    def test_overlapping_refreshes_are_serialized
      gate = Thread::Queue.new
      calls = 0
      subject = roster(fetcher: -> {(calls += 1) == 1 ? (gate.pop && ['1']) : ['1', '2']})
      first = Thread.new {subject.refresh}
      Thread.pass until first.status == 'sleep'
      second = Thread.new {subject.refresh}
      Thread.pass until ['sleep', false].include?(second.status)
      gate.push(true)

      assert_equal([1, 2], [first.value, second.value])
      assert_equal(2, subject.size)
    end

    # 🔴 **一度も引けていなければ痕跡に残し、引けたら消す**（#611 → `makoto status`）。
    def test_unloaded_followers_are_traced
      FileUtils.rm_f(Heartbeat.path)
      fail_now = true
      subject = roster(fetcher: -> {fail_now ? raise(Ginseng::GatewayError, 'down') : @list})
      subject.refresh

      assert_not_nil(Heartbeat.followers_unloaded_since)
      fail_now = false
      subject.refresh

      assert_nil(Heartbeat.followers_unloaded_since)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end

    # ⚠ 前の一覧があるときの失敗は残さない（前の一覧で答えられる）。
    def test_a_failed_refresh_with_an_old_list_is_not_traced
      FileUtils.rm_f(Heartbeat.path)
      fail_now = false
      subject = roster(fetcher: -> {fail_now ? raise(Ginseng::GatewayError, 'down') : @list})
      subject.refresh
      fail_now = true
      subject.refresh

      assert_nil(Heartbeat.followers_unloaded_since)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end

    # 🔴 **CLI の一覧は痕跡に書かない**（#640）。
    def test_a_roster_without_record_does_not_trace
      FileUtils.rm_f(Heartbeat.path)
      roster = FollowerRoster.new(fetcher: -> {raise Ginseng::GatewayError, 'down'}, record: false)
      roster.refresh

      assert_nil(Heartbeat.followers_unloaded_since)
    ensure
      FileUtils.rm_f(Heartbeat.path)
    end
  end
end
