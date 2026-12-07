#!/bin/sh
Logs=/mnt/onboard/.add/kobocloud
Lib=/mnt/onboard/.add/kobocloud/Library
SD=/mnt/sd/kobocloud
UserConfig=/mnt/onboard/.add/kobocloud/kobocloudrc
Dt="date +%Y-%m-%d_%H:%M:%S"
CURL="$KC_HOME/curl --cacert \"$KC_HOME/ca-bundle.crt\" "
PLATFORM=Kobo
KoreaderDir=/mnt/onboard/.adds/koreader
DeviceId=`cut -d, -f1 /mnt/onboard/.kobo/version 2>/dev/null`
