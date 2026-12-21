module Makoto
  # 剣崎真琴の人物設定の文書と、それを縮めた指示書が、1 回で読み切れる大きさに収まっているか（#799）。
  # 🔴 読み切れない文書に決まりを足しても、指示書や原稿を書くときに読まれず、応答に届かない。
  class PersonaDocsTest < TestCase
    # ⚠ 44KB のファイルが 1 回で最後まで読めることを確かめて、少し余裕を見た値。超えたら上げずに分ける。
    LIMIT = 50_000
    INDEX = File.join(Environment.dir, 'docs/makoto-persona.md')
    PARTS = Dir.glob(File.join(Environment.dir, 'docs/makoto-persona-*.md'))
    PROMPTS = ChatModel::PROMPT_FILES.map {|path| File.join(Environment.dir, path)}

    def test_readable_at_once
      assert_operator(PARTS.size, :>, 0)
      [INDEX, *PARTS, *PROMPTS].each do |path|
        assert_operator(File.size(path), :<=, LIMIT, "#{path} を分ける（上限は上げない）")
      end
    end

    # 索引の見出しの一覧が、分けた先の見出しと同じ（足した決まりが索引から漏れない）。
    def test_index
      PARTS.each do |path|
        assert_equal(headings(path), indexed(File.basename(path)), "索引の #{File.basename(path)} の一覧を直す")
      end
    end

    private

    def headings(path)
      return File.readlines(path, chomp: true).filter_map {|line| line[/\A\#{3,5} (.+)/, 1]}
    end

    def indexed(name)
      section = File.read(INDEX).split(/^### /).find {|v| v.start_with?("[#{name}]")}
      return section.to_s.lines(chomp: true).filter_map {|line| line[/\A *- (.+)/, 1]}
    end
  end
end
