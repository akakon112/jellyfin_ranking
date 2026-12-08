-- ============================================================
-- Jellyfin 12.4 + Playback Reporting: 曲別ランキング
-- ライブラリ「音楽」のみ / ユーザー区別なし
--artist版(jellyfin_artist_rank.sql)と同じコマンドで実行する:
--   sqlite3 -header -column playback_reporting.db < jellyfin_song_rank.sql
-- ATTACH のパスは自分の環境の jellyfin.db の絶対パスに変更してください
--   (このファイルでは /var/lib/jellyfin/data/jellyfin.db を想定)
-- ============================================================

ATTACH DATABASE '/var/lib/jellyfin/data/jellyfin.db' AS jf;

SELECT
    played."Name"                           AS Song,
    art."Name"                              AS Artist,
    COUNT(*)                               AS Plays,
    ROUND(SUM(p.PlayDuration) / 3600.0, 2) AS HoursPlayed,
    MIN(p.DateCreated)                     AS FirstPlayed,
    MAX(p.DateCreated)                     AS LastPlayed
FROM PlaybackActivity p
-- 曲の全祖先を持つ AncestorIds で再生を曲・アーティストに帰属。
-- ID正規化は lower(replace(...,'-','')): jellyfin.db の Guid は大文字+ハイフン、
-- プラグインは小文字+ハイフン無しなので両方を吸収する必要がある。
JOIN jf.AncestorIds anc
    ON lower(replace(anc.ItemId, '-', '')) = lower(replace(p.ItemId, '-', ''))
JOIN jf.BaseItems played
    ON played.Id = anc.ItemId AND played.Type LIKE '%Audio'
JOIN jf.BaseItems art
    ON art.Id = anc.ParentItemId AND art.Type LIKE '%MusicArtist'
-- ライブラリ限定: Audio の TopParentId は仮想 UserView なので使えない。
-- 再生アイテムの祖先に音楽フォルダのIdが有る再生のみを対象にする。
WHERE EXISTS (SELECT 1 FROM jf.AncestorIds inlib
              WHERE lower(replace(inlib.ItemId, '-', '')) = lower(replace(p.ItemId, '-', ''))
                AND inlib.ParentItemId = (SELECT Id FROM jf.BaseItems WHERE "Name" = '音楽'))
-- ↓ 期間指定(任意): ここに AND を追加する。
--   過去1年:  AND p.DateCreated >= datetime('now', '-1 year')
--   固定期間: AND p.DateCreated >= '2026-01-01 00:00:00'
--             AND p.DateCreated <  '2027-01-01 00:00:00'
-- datetime('now') は UTC。記録時刻がサーバーローカル(JST)なら基準を確認:
--   SELECT MIN(DateCreated), MAX(DateCreated) FROM PlaybackActivity;
GROUP BY played.Id, played."Name", art."Name"
ORDER BY Plays DESC, HoursPlayed DESC
LIMIT 50;
