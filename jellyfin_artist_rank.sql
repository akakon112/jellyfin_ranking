-- ============================================================
-- Jellyfin 12.4 + Playback Reporting: アーティストランキング
-- ライブラリ「音楽」のみ / ユーザー区別なし
--
-- 重要: ダッシュボードの Custom Query は playback_reporting.db
-- 単一ファイルにしか接続できず(単一文のみ)、アーティスト名は
-- 本体 DB(jellyfin.db)にあるため、ダッシュボードではアーティスト
-- ランキングは作れない。アーティスト集計は sqlite3 CLI で
-- ATTACH して実行する。
-- ============================================================

-- ---------- sqlite3 CLI で実行(アーティストランキング) ----------
-- Jellyfin のデータディレクトリで(リダイレクトで実行; 第2引数にファイル名を
-- 直接渡すと SQL 文字列として解釈されて syntax error になる):
--   sqlite3 playback_reporting.db < jellyfin_artist_rank.sql
-- 対話モードなら: sqlite3 playback_reporting.db  →  .read jellyfin_artist_rank.sql
-- ATTACH のパスは必ず「実際に存在する jellyfin.db の絶対パス」に変更する。
-- 存在しないパスだと SQLite は空の DB を(静かに)作成し、
-- "no such table: jf.AncestorIds" になる。位置の確認:
--   ls -l ~/.local/share/jellyfin/jellyfin.db      # Linux 既定
--   find / -name jellyfin.db 2>/dev/null           # Docker 等
--   sqlite3 <path>/jellyfin.db ".tables"           # BaseItems と AncestorIds が見えるはず
-- サーバーが起動中なら、干渉を避けてバックアップに対して実行する:
--   sqlite3 <path>/jellyfin.db ".backup /tmp/jf-copy.db"
--   → ATTACH DATABASE '/tmp/jf-copy.db' AS jf;
--
-- 先に実際の Type 文字列を確認する(12.x は FullName形式で保存されている場合があり
-- 'CollectionFolder' 等の短い名前が当たらないことがある):
--   sqlite3 <path>/jellyfin.db "SELECT Type, COUNT(*) FROM BaseItems GROUP BY Type ORDER BY 2 DESC"
--   sqlite3 <path>/jellyfin.db "SELECT Id, Name, Type FROM BaseItems WHERE Name = '音楽'"
-- 下のクエリは Type を末尾部分一致(LIKE '%xxx')で見るので、短い名前でも
-- dotted FullName(例: MediaBrowser.Controller.Entities.Audio.Audio)でも動く。

ATTACH DATABASE '/var/lib/jellyfin/data/jellyfin.db' AS jf;

SELECT
    art."Name"                             AS Artist,
    COUNT(*)                               AS Plays,
    ROUND(SUM(p.PlayDuration) / 3600.0, 2) AS HoursPlayed,
    MIN(p.DateCreated)                     AS FirstPlayed,
    MAX(p.DateCreated)                     AS LastPlayed
FROM PlaybackActivity p
-- 再生アイテムの全祖先(アルバム/アーティスト/ライブラリ)を持つ AncestorIds で
-- 曲の再生をアーティストに帰属。ID正規化は lower(replace(...,'-','')) —
-- jellyfin.db の Guid は大文字+ハイフン有り、プラグインは小文字+ハイフン無し
-- なので、ハイフ除去だけではケース不一致で 0 行になる。
JOIN jf.AncestorIds anc
    ON lower(replace(anc.ItemId, '-', '')) = lower(replace(p.ItemId, '-', ''))
JOIN jf.BaseItems played
    ON played.Id = anc.ItemId AND played.Type LIKE '%Audio'
JOIN jf.BaseItems art
    ON art.Id = anc.ParentItemId AND art.Type LIKE '%MusicArtist'
-- ライブラリ限定: Audio の TopParentId は仮想 UserView を指す(音楽 CollectionFolder
-- そのものではない)。代わりに「再生アイテムの祖先に音楽フォルダのIdが有る」で絞る。
-- 音楽フォルダのIdは: sqlite3 jellyfin.db "SELECT Id FROM BaseItems WHERE Name='音楽'"
WHERE EXISTS (SELECT 1 FROM jf.AncestorIds inlib
              WHERE lower(replace(inlib.ItemId, '-', '')) = lower(replace(p.ItemId, '-', ''))
                AND inlib.ParentItemId = '49A465C0-1ED2-7019-6A00-CAEC9490B3CB')
GROUP BY art.Id, art.Name
ORDER BY Plays DESC, HoursPlayed DESC
LIMIT 25;
-- 期間指定(任意): 上記 WHERE 相当として
--   AND p.DateCreated >= date('now', '-30 days') を JOIN 後に追加可。

-- ---------- ダッシュボード Custom Query(単一文のみ・曲名ランキング) ----------
-- playback_reporting.db の ItemName は「曲名」なのでアーティスト名は出ない。
-- 曲ごとのランキングならダッシュボードでそのまま動く:
--
-- SELECT ItemName AS Song,
--        COUNT(*) AS Plays,
--        ROUND(SUM(PlayDuration) / 3600.0, 2) AS HoursPlayed
-- FROM PlaybackActivity
-- WHERE ItemType = 'Audio'
-- GROUP BY ItemName
-- ORDER BY Plays DESC
-- LIMIT 25;

-- ---------- (参考) AncestorIds が無い場合のフォールバック(親チェーン) ----------
-- sqlite3 jellyfin.db ".tables" に BaseItems のある AncestorIds の無い環境用。
-- 帰属はアルバム・アーティスト経由(複数アーティストの曲はアルバム・アーティストに計上)。
-- SELECT art."Name" AS Artist, COUNT(*) AS Plays,
--        ROUND(SUM(p.PlayDuration)/3600.0, 2) AS HoursPlayed
-- FROM PlaybackActivity p
-- JOIN jf.BaseItems track ON lower(replace(track.Id,'-','')) = lower(replace(p.ItemId,'-',''))
--    AND track.Type LIKE '%Audio'
-- JOIN jf.BaseItems album ON album.Id = track.ParentId AND album.Type LIKE '%MusicAlbum'
-- JOIN jf.BaseItems art  ON art.Id = album.ParentId AND art.Type LIKE '%MusicArtist'
-- JOIN jf.BaseItems lib  ON lib.Id = art.ParentId AND lib."Name" = '音楽'
-- GROUP BY art.Id, art.Name
-- ORDER BY Plays DESC, HoursPlayed DESC
-- LIMIT 25;

-- ---------- (参考) AlbumArtists 列で帰属する CLI 版 ----------
-- 複数アーティストの曲は「A|B」連結文字列のまま別枠になる。
-- SELECT i.AlbumArtists AS Artist, COUNT(*) AS Plays,
--        ROUND(SUM(p.PlayDuration)/3600.0, 2) AS HoursPlayed
-- FROM PlaybackActivity p
-- JOIN jf.BaseItems i
--     ON replace(i.Id,'-','') = replace(p.ItemId,'-','')
--    AND i.Type = 'Audio' AND i.MediaType = 'Audio'
-- WHERE i.TopParentId IN (SELECT Id FROM jf.BaseItems
--                         WHERE Type = 'CollectionFolder' AND "Name" = '音楽')
-- GROUP BY Artist ORDER BY Plays DESC LIMIT 25;
