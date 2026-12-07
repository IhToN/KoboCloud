#!/bin/sh
# Progress backup backend that stores the backups in a local directory:
#   PROGRESS_BACKUP=local:/path/to/directory
# The backups of each user go to <directory>/KoboCloud-progress/<user>/
# See progressBackup.sh for the commands.

target="$1"
user="$2"
command="$3"

if [ -z "$target" ]; then
    echo "Progress backup: the local backend needs a directory (PROGRESS_BACKUP=local:/path)" >&2
    exit 1
fi

dir="$target/KoboCloud-progress/$user"

case "$command" in
    put)
        mkdir -p "$dir" && cp "$4" "$dir/$5.part" && mv "$dir/$5.part" "$dir/$5"
        ;;
    get)
        cp "$dir/$4" "$5"
        ;;
    list)
        # an empty list when there is no backup yet, an error when the directory cannot exist
        mkdir -p "$dir" 2>/dev/null || exit 1
        ls "$dir"
        ;;
    delete)
        rm -f "$dir/$4"
        ;;
    *)
        echo "Progress backup: unknown command '$command'" >&2
        exit 1
        ;;
esac
