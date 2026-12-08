using Toybox.Application;
using Toybox.WatchUi;

// 앱 진입점. manifest.xml 의 entry="zzPowerPlusApp" 와 일치해야 한다.
class zzPowerPlusApp extends Application.AppBase {

    hidden var mView = null;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
    }

    function onStop(state) {
        if (mView != null) {
            mView.persist();
        }
    }

    // 업데이트한 기기의 설정 화면에도 새 버전이 보이게 덮어쓴다.
    // onStart() 는 백그라운드에서도 불려 설정을 못 쓰므로 여기서 한다
    const APP_VERSION = "1.0.3";

    function getInitialView() {
        if (Application.Properties.getValue("appVersion") != APP_VERSION) {
            migrate();
            Application.Properties.setValue("appVersion", APP_VERSION);
        }
        mView = new zzPowerPlusView();
        return [ mView ];
    }

    // 1.0.2 까지는 "파워존 직접 입력" 스위치로 정했다. 이제 "파워존 계산기준"
    // 목록 하나로 정하므로 보던 존이 바뀌지 않게 옮겨 준다 (켜져 있었으면 7 = 수동 입력)
    hidden function migrate() {
        try {
            if (Application.Properties.getValue("manualPowerZone") == true) {
                Application.Properties.setValue("calcTypePZ", 7);
            }
        } catch (ex) {
        }
    }

    // 기기가 주간 <-> 야간으로 바뀔 때 (API 4.1.2 이상)
    function onNightModeChanged() {
        if (mView != null) { mView.readNightMode(); }
        WatchUi.requestUpdate();
    }

    // Connect IQ 앱 / Garmin Express 에서 설정 변경 시 호출
    function onSettingsChanged() {
        Config.invalidate();
        Zones.loadBounds();
        if (mView != null) {
            mView.onSettingsChanged();
        }
        WatchUi.requestUpdate();
    }
}
