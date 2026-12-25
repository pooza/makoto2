Sequel.migration do
  # 自分から話しかけようとした投稿（#780）。🔴 **同じ投稿に 2 度 LLM を呼ばない**（再起動でプロセスの記憶が消えても）。
  #
  # ⚠ 入れるのは `outreach_try` だけ（ほかの kind は nil）。⚠ 本文は持たない（ID だけ）。
  # ⚠ 行は試行・投稿のたびに 1 行のまま（多くて 1 日 4 行・増え方はほとんど変わらない）。
  change do
    alter_table(:chat_event) do
      add_column :status_id, String
      add_index [:kind, :status_id]
    end
  end
end
