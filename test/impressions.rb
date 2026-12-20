require 'tmpdir'

module Makoto
  class ImpressionsTest < TestCase
    def setup
      super
      @dir = Dir.mktmpdir
      @path = File.join(@dir, 'impressions.yaml')
    end

    def teardown
      FileUtils.rm_rf(@dir)
      super
    end

    def write(text)
      File.write(@path, text)
      return Impressions.new(@path)
    end

    # 🔴 **拠り所（`basis`）は渡さない。**⚠ 無い項目はキーごと付けない。
    def test_find
      impressions = write(<<~YAML)
        cure_a:
          text: 感想
          if_asked:
            - 事実
            - ' '
          note: 決まり
          basis: 控え
        cure_b:
          text: 感想だけ
          basis: 控え
        cure_c:
          basis: 控えだけ
        cure_d: 形が違う
      YAML

      assert_equal({impression: '感想', if_asked: ['事実'], note: '決まり'}, impressions.find('cure_a'))
      assert_equal({impression: '感想だけ'}, impressions.find('cure_b'))
      ['cure_c', 'cure_d', 'cure_e', nil].each {|key| assert_nil(impressions.find(key))}
    end

    # ⚠ **無ければ添えない**（手元・CI には makoto-scripts が無いことがある）。
    def test_missing_file_is_nil
      assert_nil(Impressions.new(File.join(@dir, 'nothing.yaml')).find('cure_a'))
    end

    # 🔴 **書き損じがあっても例外を上げない**（`lookup_precure` ごと止めない）。
    def test_broken_file_is_nil
      assert_nil(write("cure_a: [\n").find('cure_a'))
      assert_nil(write("- cure_a\n").find('cure_a'))
      assert_nil(write('').find('cure_a'))
    end
  end
end
