#!/bin/bash
# 画面の試験に使う iPad のシミュレーターを開き、その番号を出す。
#
# シミュレーターは、アプリのほかに 160 を超えるプログラムを裏で動かす。CI の Mac はそれだけで手一杯になり、フォルダを選ぶ画面が
# 1 分たっても出ないことがあった。特に apsd（通知）は、Apple のサーバーへのつなぎ直しを休みなく繰り返し、大量の記録を書く。
# そこで、試験に関係のないものを止めてから開く。
set -euo pipefail
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print([d["udid"] for key in sorted(devices) if "iOS-26" in key for d in devices[key] if d["name"].startswith("iPad")][-1])')

off=(
  # 通知とメッセージ
  apsd identityservicesd ids_simd
  # 壁紙とウィジェット
  PosterBoard chronod liveactivitiesd
  # Siri、ショートカット、提案
  siriactionsd siriinferenced siriknowledged siri.context.service suggestd parsecd parsec-fbf proactiveeventtrackerd triald
  intelligenceplatformd intelligencecontextd intelligenceflowd intelligencetasksd generativeexperiencesd knowledgeconstructiond
  # 写真
  photoanalysisd mediaanalysisd mediaanalysisd.service assetsd assetsd.nebulad cloudphotod mediastream.mstreamd
  # App Store とメディア
  appstored appstorecomponentsd itunescloudd itunesstored storekitd amsaccountsd amsengagementd amsondevicestoraged
  passd financed merchantd videosubscriptionsd musicd managedappdistributiond
  # ヘルスケアとホーム
  healthd healthappd healthcontentd healtheventsd healthrecordsd finhealthd fitcore fitcore.session fitnesscoachingd fitnessintelligenced
  activityawardsd activitysharingd homed homeeventsd
  # ニュース、天気、地図、メール、Safari
  newsd weatherd tipsd navd Maps.mapssyncd Maps.mapspushd Maps.geocorrectiond maps.destinationd email.maild exchangesyncd
  SafariBookmarksSyncAgent Safari.SafeBrowsing.Service Safari.passwordbreachd safarifetcherd webkit.webpushd WebBookmarks.webbookmarksd swcd
  # ほかの端末とのやり取り、家族、利用の記録、端末の管理
  rapportd companiond wcd findmy.findmylocated tvremoted avatarsd stickersd familycircled FamilyControlsAgent ScreenTimeAgent
  UsageTrackingAgent rtcreportingd geoanalyticsd securityuploadd ap.adprivacyd ap.promotedcontentd remotemanagementd managedassetsd
)
# シミュレーターの launchd は、開く時にこのファイルを読み、true と書かれたものを動かさない
store=/private/var/tmp/com.apple.CoreSimulator.SimDevice.$udid
mkdir -p -m 700 "$store"
printf 'com.apple.%s\n' "${off[@]}" | python3 -c '
import os, plistlib, sys
path = sys.argv[1]
entries = plistlib.load(open(path, "rb")) if os.path.exists(path) else {}
entries.update(dict.fromkeys(sys.stdin.read().split(), True))
with open(path, "wb") as file:
    plistlib.dump(entries, file)' "$store/disabled.plist"

{
  # Mac のほうでは、記録の中継、Spotlight、Dock、iCloud を止める。Spotlight と Dock は、落ちては開き直すことを繰り返している
  sudo launchctl unload -w /System/Library/LaunchDaemons/com.apple.diagnosticd.plist
  sudo mdutil -a -i off
  for name in Spotlight Dock.agent bird; do launchctl bootout "gui/$(id -u)/com.apple.$name"; done
} >&2 || true

xcrun simctl boot "$udid" >&2
# 記録を中継する diagnosticd だけは、上のファイルに書いても動く
xcrun simctl spawn "$udid" launchctl bootout system/com.apple.diagnosticd >&2 || true
echo "$udid"
