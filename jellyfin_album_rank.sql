-- ============================================================
-- Jellyfin 12.4 + Playback Reporting: アルバム別ランキング
-- ライブラリ「音楽」のみ / ユーザー区別なし
--artist版(jellyfin_artist_rank.sql)と同じコマンドで実行する:
--   sqlite3 -header -column playback_reporting.db < jellyfin_album_rank.sql
-- ATTACH のパスは自分の環境の jellyfin.db の絶対パスに変更してください
--   (このファイルでは /var/lib/jellyfin/data/jellyfin.db を想定)
-- ============================================================

ATTACH DATABASE '/var/lib/jellyfin/data/jellyfin.db' AS jf;

SELECT
    alb."Name"                             AS Album,
    art."Name"                             AS Artist,
    COUNT(*)                               AS Plays,        -- 収録曲の再生回数
    ROUND(SUM(p.PlayDuration) / 3600.0, 2) AS HoursPlayed,
    MIN(p.DateCreated)                     AS FirstPlayed,
    MAX(p.DateCreated)                     AS LastPlayed
FROM PlaybackActivity p
-- 再生された曲の祖先(アルバム/アーティスト/ライブラリ)を持つ AncestorIds で
-- 曲の再生をアルバムに帰属。ID正規化は lower(replace(...,'-',''))。
JOIN jf.AncestorIds anc
    ON lower(replace(anc.ItemId, '-', '')) = lower(replace(p.ItemId, '-', ''))
JOIN jf.BaseItems alb
    ON alb.Id = anc.ParentItemId AND alb.Type LIKE '%MusicAlbum'
JOIN jf.BaseItems art
    ON art.Id = alb.ParentId AND art.Type LIKE '%MusicArtist'
-- ライブラリ限定: 再生アイテムの祖先に音楽フォルダのIdが有る再生のみ。
WHERE EXISTS (SELECT 1 FROM jf.AncestorIds inlib
              WHERE lower(replace(inlib.ItemId, '-', '')) = lower(replace(p.ItemId, '-', ''))
                AND inlib.ParentItemId = (SELECT Id FROM jf.BaseItems WHERE "Name" = '音楽'))
-- ↓ 期間指定(任意): ここに AND を追加する。
--   過去1年:  AND p.DateCreated >= datetime('now', '-1 year')
--   固定期間: AND p.DateCreated >= '2026-01-01 00:00:00'
--             AND p.DateCreated <  '2027-01-01 00:00:00'
-- datetime('now') は UTC。記録時刻がサーバーローカル(JST)なら基準を確認:
--   SELECT MIN(DateCreated), MAX(DateCreated) FROM PlaybackActivity;
GROUP BY alb.Id, alb."Name", art."Name"
ORDER BY Plays DESC, HoursPlayed DESC
LIMIT 50;
