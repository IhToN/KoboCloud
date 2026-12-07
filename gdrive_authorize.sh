#!/bin/sh
# Authorizes KoboCloud to store the reading progress backups in Google Drive.
# Run it on a computer, once per device:
#
#   ./gdrive_authorize.sh <client id> <client secret> [output file]
#
# It writes the file gdrive_token, to be copied to the .add/kobocloud
# directory of the device. See the README for how to get the client id.

clientId="$1"
clientSecret="$2"
output="${3:-gdrive_token}"
scope="https://www.googleapis.com/auth/drive.file"

if [ -z "$clientId" ] || [ -z "$clientSecret" ]; then
    echo "Usage: $0 <client id> <client secret> [output file]"
    exit 1
fi

# print the value of the field $1 of the JSON read from stdin
jsonValue() {
    tr ',{}' '\n\n\n' | sed -n 's/^[[:space:]]*"'"$1"'"[[:space:]]*:[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}[[:space:]]*$/\1/p' | head -n 1
}

response=`curl --silent https://oauth2.googleapis.com/device/code \
    --data-urlencode "client_id=$clientId" \
    --data-urlencode "scope=$scope"`
deviceCode=`printf '%s\n' "$response" | jsonValue device_code`
userCode=`printf '%s\n' "$response" | jsonValue user_code`
url=`printf '%s\n' "$response" | jsonValue verification_url`
interval=`printf '%s\n' "$response" | jsonValue interval`
expires=`printf '%s\n' "$response" | jsonValue expires_in`

if [ -z "$deviceCode" ] || [ -z "$userCode" ]; then
    echo "Google did not accept the request:"
    echo "$response"
    exit 1
fi
case "$interval" in ''|*[!0-9]*) interval=5 ;; esac
case "$expires" in ''|*[!0-9]*) expires=1800 ;; esac

echo
echo "Open $url in a browser, sign in with the Google account"
echo "that will hold the backups, and enter this code:"
echo
echo "    $userCode"
echo
echo "Waiting for the authorization..."

waited=0
while [ "$waited" -lt "$expires" ]; do
    sleep "$interval"
    waited=$(($waited + $interval))
    response=`curl --silent https://oauth2.googleapis.com/token \
        --data-urlencode "client_id=$clientId" \
        --data-urlencode "client_secret=$clientSecret" \
        --data-urlencode "device_code=$deviceCode" \
        --data-urlencode "grant_type=urn:ietf:params:oauth:grant-type:device_code"`
    refreshToken=`printf '%s\n' "$response" | jsonValue refresh_token`
    if [ -n "$refreshToken" ]; then
        umask 077
        printf 'client_id=%s\nclient_secret=%s\nrefresh_token=%s\n' "$clientId" "$clientSecret" "$refreshToken" > "$output"
        echo "Done. Copy the file $output to the .add/kobocloud directory of the device."
        exit 0
    fi
    error=`printf '%s\n' "$response" | jsonValue error`
    case "$error" in
        authorization_pending) ;;
        slow_down) interval=$(($interval + 5)) ;;
        *)
            echo "The authorization failed: $error"
            exit 1
            ;;
    esac
done

echo "The code expired. Run the script again."
exit 1
