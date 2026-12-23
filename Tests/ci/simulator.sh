#!/bin/bash
# 画面の試験に使う iPad のシミュレーターを開き、その番号を出す。
#
# シミュレーターは、アプリのほかに 200 を超えるプログラムを裏で動かす。CI の Mac ではそれだけで手一杯になり、
# 画面が出るのに何分もかかる。そこで、試験に関係のないものを止めてから開く。
set -euo pipefail
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print([d["udid"] for key in sorted(devices) if "iOS-26" in key for d in devices[key] if d["name"].startswith("iPad")][-1])')

# diagnosticd は、誰も見ていない記録を中継し続ける。Mac とシミュレーターの両方で動いている。
sudo launchctl unload -w /System/Library/LaunchDaemons/com.apple.diagnosticd.plist >&2 || true

off=(
  diagnosticd ReportCrash
  # 通知とメッセージ
  apsd identityservicesd ids_simd imagent imdpersistence.IMDPersistenceAgent
  # 壁紙とウィジェット
  PosterBoard chronod liveactivitiesd
  # Siri と提案
  siriactionsd siriinferenced siriknowledged siri.context.service suggestd parsecd parsec-fbf proactiveeventtrackerd
  intelligenceplatformd intelligencecontextd intelligenceflowd intelligencetasksd generativeexperiencesd knowledgeconstructiond
  duetexpertd triald
  # 写真
  photoanalysisd mediaanalysisd mediaanalysisd.service assetsd assetsd.nebulad cloudphotod mediastream.mstreamd
  # App Store とメディア
  appstored appstorecomponentsd itunescloudd itunesstored storekitd amsaccountsd amsengagementd amsondevicestoraged passd financed merchantd
  videosubscriptionsd musicd managedappdistributiond
  # ヘルスケアとホーム
  healthd healthappd healthcontentd healtheventsd healthrecordsd finhealthd homed homeeventsd fitcore fitcore.session fitnesscoachingd
  fitnessintelligenced activityawardsd activitysharingd
  # ニュース、天気、地図、メール、Safari
  newsd weatherd tipsd navd Maps.mapssyncd Maps.mapspushd Maps.geocorrectiond maps.destinationd email.maild exchangesyncd
  SafariBookmarksSyncAgent Safari.SafeBrowsing.Service Safari.passwordbreachd safarifetcherd webkit.webpushd WebBookmarks.webbookmarksd swcd
  # ほかの端末とのやり取り、家族、利用の記録
  rapportd companiond wcd findmy.findmylocated tvremoted avatarsd stickersd familycircled FamilyControlsAgent ScreenTimeAgent UsageTrackingAgent
  rtcreportingd geoanalyticsd securityuploadd ap.adprivacyd ap.promotedcontentd remotemanagementd managedassetsd
)
xcrun simctl boot "$udid" "${off[@]/#/--disabledJob=com.apple.}" >&2
echo "$udid"
