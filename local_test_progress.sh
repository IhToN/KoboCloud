#!/bin/bash
# Tests the reading progress backup.
#   ./local_test_progress.sh           uses the "local" backend, no network needed
#   ./local_test_progress.sh gdrive    uses Google Drive (needs /tmp/KoboCloud/gdrive_token,
#                                      see gdrive_authorize.sh)

. src/usr/local/kobocloud/config_pc.sh

Remote=/tmp/KoboCloud/progress-remote
Spec=${1:-local:$Remote}
Backend=src/usr/local/kobocloud/progressBackend_${Spec%%:*}.sh
Target=`echo "$Spec" | sed -n 's/^[^:]*://p'`
Alice=kobocloud-test-alice
Bob=kobocloud-test-bob
State=$Logs/progress
Sidecar="$Lib/series/book.sdr"

fail() {
    echo "FAILED: $1"
    exit 1
}

backups() {
    $Backend "$Target" "$1" list | grep -c '^progress-.*\.tar\.gz$'
}

# remove what an earlier run left on the remote
clean() {
    $Backend "$Target" "$1" list | while read name; do
        $Backend "$Target" "$1" delete "$name"
    done
}

sync() {
    sleep 1 # backup names have a resolution of one second
    src/usr/local/kobocloud/get.sh TEST > "$Logs/get.log" 2>&1
}

setConfig() {
    printf 'PROGRESS_BACKUP=%s\nPROGRESS_USER=%s\nPROGRESS_KEEP=%s\n' "$Spec" "$1" "$2" > $UserConfig
}

rm -rf "$Lib" "$Remote" "$State" "$KoreaderDir"
mkdir -p "$Sidecar" "$KoreaderDir/hashdocsettings/ab/abcdef.sdr"
touch "$Lib/series/book.epub"
echo "page 10" > "$Sidecar/metadata.epub.lua"
echo "page 5" > "$KoreaderDir/hashdocsettings/ab/abcdef.sdr/metadata.epub.lua"
mkdir -p "$Logs"
$Backend "$Target" $Alice list > /dev/null || fail "the backend does not work"
clean $Alice
clean $Bob
setConfig $Alice 3

echo "Backup is created"
sync
[ "`backups $Alice`" = 1 ] || fail "expected 1 backup, got `backups $Alice`"

echo "Unchanged progress is not backed up again"
sync
[ "`backups $Alice`" = 1 ] || fail "expected 1 backup, got `backups $Alice`"

echo "Changed progress is backed up"
echo "page 20" > "$Sidecar/metadata.epub.lua"
sync
[ "`backups $Alice`" = 2 ] || fail "expected 2 backups, got `backups $Alice`"

echo "Missing progress is restored"
rm -rf "$Sidecar" "$KoreaderDir/hashdocsettings"
sync
[ "`cat "$Sidecar/metadata.epub.lua" 2>/dev/null`" = "page 20" ] || fail "library sidecar not restored"
[ -f "$KoreaderDir/hashdocsettings/ab/abcdef.sdr/metadata.epub.lua" ] || fail "KOReader sidecar not restored"
[ "`backups $Alice`" = 2 ] || fail "restore created a new backup"

echo "Existing progress is not overwritten"
echo "page 30" > "$Sidecar/metadata.epub.lua"
sync
[ "`cat "$Sidecar/metadata.epub.lua"`" = "page 30" ] || fail "sidecar was overwritten"
[ "`backups $Alice`" = 3 ] || fail "expected 3 backups, got `backups $Alice`"

echo "Progress of a book that is gone is not restored"
rm -rf "$Sidecar" "$Lib/series/book.epub"
sync
[ ! -e "$Sidecar" ] || fail "sidecar restored without its book"

echo "Progress returns when the book comes back"
touch "$Lib/series/book.epub"
sync
[ "`cat "$Sidecar/metadata.epub.lua" 2>/dev/null`" = "page 30" ] || fail "sidecar not restored with its book"
[ "`backups $Alice`" = 3 ] || fail "expected 3 backups, got `backups $Alice`"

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
[ "`backups $Alice`" = 3 ] || fail "expected 3 backups, got `backups $Alice`"

echo "Each user has its own backups"
setConfig $Bob 3
rm -rf "$State"
echo "page 99" > "$Sidecar/metadata.epub.lua"
sync
[ "`backups $Bob`" = 1 ] || fail "expected 1 backup for bob, got `backups $Bob`"
[ "`backups $Alice`" = 3 ] || fail "the backups of alice changed"
[ "`cat "$Sidecar/metadata.epub.lua"`" = "page 99" ] || fail "progress of bob was overwritten"

echo "Nothing is backed up on a reset device when the remote cannot be reached"
rm -rf "$State"
printf 'PROGRESS_BACKUP=local:/dev/null/unreachable\nPROGRESS_USER=%s\n' $Alice > $UserConfig
echo "page 100" > "$Sidecar/metadata.epub.lua"
sync
grep -q "cannot be reached" "$Logs/get.log" || fail "a backup was attempted without the remote"
[ ! -f "$State/last.md5" ] || fail "a backup was recorded without the remote"

clean $Alice
clean $Bob
echo "All progress backup tests passed"
exit 0
