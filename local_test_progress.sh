#!/bin/bash
# Tests the reading progress backup with the "local" backend. No network needed.

. src/usr/local/kobocloud/config_pc.sh

Remote=/tmp/KoboCloud/progress-remote
State=$Logs/progress
Sidecar="$Lib/series/book.sdr"

fail() {
    echo "FAILED: $1"
    exit 1
}

backups() {
    ls "$Remote/KoboCloud-progress/$1" 2>/dev/null | grep -c '^progress-.*\.tar\.gz$'
}

sync() {
    sleep 1 # backup names have a resolution of one second
    src/usr/local/kobocloud/get.sh TEST > "$Logs/get.log" 2>&1
}

setConfig() {
    printf 'PROGRESS_BACKUP=local:%s\nPROGRESS_USER=%s\nPROGRESS_KEEP=%s\n' "$Remote" "$1" "$2" > $UserConfig
}

rm -rf "$Lib" "$Remote" "$State" "$KoreaderDir"
mkdir -p "$Sidecar" "$KoreaderDir/hashdocsettings/ab/abcdef.sdr"
touch "$Lib/series/book.epub"
echo "page 10" > "$Sidecar/metadata.epub.lua"
echo "page 5" > "$KoreaderDir/hashdocsettings/ab/abcdef.sdr/metadata.epub.lua"
setConfig alice 3

echo "Backup is created"
sync
[ "`backups alice`" = 1 ] || fail "expected 1 backup, got `backups alice`"

echo "Unchanged progress is not backed up again"
sync
[ "`backups alice`" = 1 ] || fail "expected 1 backup, got `backups alice`"

echo "Changed progress is backed up"
echo "page 20" > "$Sidecar/metadata.epub.lua"
sync
[ "`backups alice`" = 2 ] || fail "expected 2 backups, got `backups alice`"

echo "Missing progress is restored"
rm -rf "$Sidecar" "$KoreaderDir/hashdocsettings"
sync
[ "`cat "$Sidecar/metadata.epub.lua" 2>/dev/null`" = "page 20" ] || fail "library sidecar not restored"
[ -f "$KoreaderDir/hashdocsettings/ab/abcdef.sdr/metadata.epub.lua" ] || fail "KOReader sidecar not restored"
[ "`backups alice`" = 2 ] || fail "restore created a new backup"

echo "Existing progress is not overwritten"
echo "page 30" > "$Sidecar/metadata.epub.lua"
sync
[ "`cat "$Sidecar/metadata.epub.lua"`" = "page 30" ] || fail "sidecar was overwritten"
[ "`backups alice`" = 3 ] || fail "expected 3 backups, got `backups alice`"

echo "Progress of a book that is gone is not restored"
rm -rf "$Sidecar" "$Lib/series/book.epub"
sync
[ ! -e "$Sidecar" ] || fail "sidecar restored without its book"

echo "Progress returns when the book comes back"
touch "$Lib/series/book.epub"
sync
[ "`cat "$Sidecar/metadata.epub.lua" 2>/dev/null`" = "page 30" ] || fail "sidecar not restored with its book"
[ "`backups alice`" = 3 ] || fail "expected 3 backups, got `backups alice`"

echo "Progress is restored on a reset device"
rm -rf "$Sidecar"
rm -rf "$State" "$KoreaderDir/hashdocsettings"
sync
[ "`cat "$Sidecar/metadata.epub.lua" 2>/dev/null`" = "page 30" ] || fail "sidecar not restored from the remote"

echo "Old backups are removed"
for page in 40 50 60; do
    echo "page $page" > "$Sidecar/metadata.epub.lua"
    sync
done
[ "`backups alice`" = 3 ] || fail "expected 3 backups, got `backups alice`"

echo "Each user has its own backups"
setConfig bob 3
rm -rf "$State"
echo "page 99" > "$Sidecar/metadata.epub.lua"
sync
[ "`backups bob`" = 1 ] || fail "expected 1 backup for bob, got `backups bob`"
[ "`backups alice`" = 3 ] || fail "the backups of alice changed"
[ "`cat "$Sidecar/metadata.epub.lua"`" = "page 99" ] || fail "progress of bob was overwritten"

echo "All progress backup tests passed"
exit 0
