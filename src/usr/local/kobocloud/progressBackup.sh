#!/bin/sh
# Backs up the KOReader reading progress (the "*.sdr" sidecar directories)
# and restores the sidecars that went missing.
#
# Enabled by these lines in kobocloudrc:
#   PROGRESS_BACKUP=<backend>[:<target>]   e.g. PROGRESS_BACKUP=local:/mnt/onboard/progress
#   PROGRESS_USER=<name>                   optional, one folder per user (default: device serial)
#   PROGRESS_KEEP=<number>                 optional, backups to keep (default: 10)
#
# A backend is a script named progressBackend_<backend>.sh, called as:
#   progressBackend_<backend>.sh <target> <user> put <local file> <remote name>
#   progressBackend_<backend>.sh <target> <user> get <remote name> <local file>
#   progressBackend_<backend>.sh <target> <user> list            (one remote name per line)
#   progressBackend_<backend>.sh <target> <user> delete <remote name>

#load config
. $(dirname $0)/config.sh

readSetting() {
    grep "^$1=" "$UserConfig" | tail -n 1 | sed -e 's/^[^=]*=//' -e 's/[[:space:]]*$//'
}

backupSpec=`readSetting PROGRESS_BACKUP`
if [ -z "$backupSpec" ]; then
    exit 0
fi

backend=`printf '%s' "$backupSpec" | sed 's/:.*//'`
target=`printf '%s' "$backupSpec" | sed -n 's/^[^:]*://p'`
backendScript="$KC_HOME/progressBackend_$backend.sh"
if [ ! -f "$backendScript" ]; then
    echo "Progress backup: unknown backend '$backend'"
    exit 1
fi

user=`readSetting PROGRESS_USER`
if [ -z "$user" ]; then
    user="$DeviceId"
fi
user=`printf '%s' "$user" | sed 's/[^A-Za-z0-9._-]/_/g'`
if [ -z "$user" ]; then
    echo "Progress backup: no user name and no device id, giving up"
    exit 1
fi

keep=`readSetting PROGRESS_KEEP`
case "$keep" in
    ''|*[!0-9]*|0) keep=10 ;;
esac

State="$Logs/progress"
Work="/tmp/kobocloud-progress.$$"
lastArchive="$State/last.tar.gz"
lastSignature="$State/last.md5"

mkdir -p "$State"
rm -rf "$Work"
mkdir -p "$Work"

store() {
    "$backendScript" "$target" "$user" "$@"
}

# does the book that belongs to the sidecar directory $1 exist?
bookExists() {
    base=`printf '%s' "$1" | sed 's/\.sdr$//'`
    for candidate in "$base".*; do
        case "$candidate" in
            *.sdr) ;;
            *) [ -f "$candidate" ] && return 0 ;;
        esac
    done
    return 1
}

# copy the sidecar directories found in $1 to $2, keeping the relative paths
# and replacing the ones that are already in $2
copySidecars() {
    [ -d "$1" ] || return
    (cd "$1" && find . -type d -name '*.sdr') | sed 's|^\./||' |
    while IFS= read -r sidecar; do
        mkdir -p "$2/`dirname "$sidecar"`"
        rm -rf "$2/$sidecar"
        cp -Rp "$1/$sidecar" "$2/$sidecar"
    done
}

# copy the sidecar directories found in $1 to $2 when they are missing there
# $3 = "books": only when the book of the sidecar is present
restoreSidecars() {
    [ -d "$1" ] || return
    (cd "$1" && find . -type d -name '*.sdr') | sed 's|^\./||' |
    while IFS= read -r sidecar; do
        if [ -e "$2/$sidecar" ]; then
            continue
        fi
        if [ "$3" = "books" ] && ! bookExists "$2/$sidecar"; then
            continue
        fi
        echo "Progress backup: restoring $sidecar"
        mkdir -p "$2/`dirname "$sidecar"`"
        cp -Rp "$1/$sidecar" "$2/$sidecar"
    done
}

# a checksum of the staged files, to tell whether anything changed
stageSignature() {
    (cd "$Work/stage" && find . -type f | sort |
    while IFS= read -r file; do
        echo "$file"
        md5sum < "$file"
    done) | md5sum | sed 's/ .*//'
}

### 1. restore the sidecars that are missing, from the last backup

if [ ! -f "$lastArchive" ]; then
    # nothing known locally (new or reset device): look for a backup on the remote.
    # Without an answer nothing is backed up, as the new backup would not
    # contain the progress that is only in the remote ones.
    if ! store list > "$Work/remote.list"; then
        echo "Progress backup: the remote cannot be reached, will retry on the next sync"
        rm -rf "$Work"
        exit 1
    fi
    latest=`grep '^progress-.*\.tar\.gz$' "$Work/remote.list" | sort | tail -n 1`
    if [ -n "$latest" ]; then
        echo "Progress backup: fetching $latest"
        if store get "$latest" "$Work/fetched.tar.gz" && [ -s "$Work/fetched.tar.gz" ]; then
            mv "$Work/fetched.tar.gz" "$lastArchive"
        else
            echo "Progress backup: could not fetch $latest, will retry on the next sync"
            rm -rf "$Work"
            exit 1
        fi
    fi
fi

if [ -f "$lastArchive" ]; then
    mkdir -p "$Work/restore"
    if gzip -dc "$lastArchive" | tar -xf - -C "$Work/restore"; then
        restoreOk=1
        restoreSidecars "$Work/restore/library" "$Lib" books
        if [ -d "$KoreaderDir" ]; then
            restoreSidecars "$Work/restore/koreader/docsettings" "$KoreaderDir/docsettings"
            restoreSidecars "$Work/restore/koreader/hashdocsettings" "$KoreaderDir/hashdocsettings"
        fi
    else
        echo "Progress backup: the last backup cannot be read, not restoring"
    fi
fi

### 2. back up the current sidecars, if they changed since the last backup

mkdir -p "$Work/stage"
# start from the last backup: the progress of a book that is not on the device
# at the moment stays in the backups, and comes back with the book
if [ "$restoreOk" = 1 ]; then
    cp -Rp "$Work/restore/." "$Work/stage/"
fi
copySidecars "$Lib" "$Work/stage/library"
copySidecars "$KoreaderDir/docsettings" "$Work/stage/koreader/docsettings"
copySidecars "$KoreaderDir/hashdocsettings" "$Work/stage/koreader/hashdocsettings"

signature=`stageSignature`
fileCount=`cd "$Work/stage" && find . -type f | wc -l | tr -d ' '`

if [ "$fileCount" -eq 0 ]; then
    echo "Progress backup: no reading progress found, nothing to back up"
elif [ -f "$lastSignature" ] && [ "`cat "$lastSignature"`" = "$signature" ]; then
    echo "Progress backup: no change since the last backup"
else
    name="progress-`date +%Y%m%d-%H%M%S`.tar.gz"
    roots=`cd "$Work/stage" && ls`
    if (cd "$Work/stage" && tar -cf - $roots) | gzip > "$Work/$name" && store put "$Work/$name" "$name"; then
        echo "Progress backup: saved $name for user $user ($fileCount files)"
        mv "$Work/$name" "$lastArchive"
        echo "$signature" > "$lastSignature"

        # remove the oldest backups
        backups=`store list | grep '^progress-.*\.tar\.gz$' | sort`
        total=`printf '%s\n' "$backups" | grep -c .`
        excess=$(($total - $keep))
        if [ "$excess" -gt 0 ]; then
            printf '%s\n' "$backups" | head -n "$excess" |
            while IFS= read -r old; do
                echo "Progress backup: removing old backup $old"
                store delete "$old"
            done
        fi
    else
        echo "Progress backup: could not save the backup, will retry on the next sync"
    fi
fi

rm -rf "$Work"
