using Toybox.Application.Properties;
using Toybox.Application.Storage;
using Toybox.Lang;
using Toybox.UserProfile;

// 파워존 계산 + 존별 누적 시간.
//
// 경계값 6개 = [Z1 최대, Z2 최대, Z3 최대, Z4 최대, Z5 최대, Z6 최대] (W). Z7 은 Z6 최대 초과.
// 존 번호는 가민 기기와 같은 소수 표기: Z4 구간의 30% 지점이면 4.3.
// 운동 형태 판정용으로 스윗스팟(FTP 88~95%)과 200% 이상 시간도 따로 센다 (존 시간에도 포함).
module Zones {

    const N = 7;
    const STORE_KEY = "pz";

    // FTP 기준 비율 (calcTypePZ, zzPowerChart 와 같은 값)
    //  0 Coggan  55 / 75 / 90 / 105 / 120 / 150 %
    //  1 Stages  59 / 79 / 90 / 104 / 120 / 150 %
    const CALC = [
        [0.55, 0.75, 0.90, 1.05, 1.20, 1.50],
        [0.59, 0.79, 0.90, 1.04, 1.20, 1.50]
    ];

    var bounds = null;                      // 6개 경계값 or null
    var ssLo = 176;                         // 스윗스팟 하한 (FTP 88%)
    var ssHi = 190;                         // 스윗스팟 상한 (FTP 95%)
    var nmLo = 400;                         // 200% 이상
    var ms = [0, 0, 0, 0, 0, 0, 0];         // 존별 누적 시간 (ms, 타이머가 도는 동안만)
    var ssMs = 0;
    var nmMs = 0;

    const SIG_KEY = "pzsrc";   // 마지막으로 존 값을 적을 때의 계산기준 [기준, FTP]

    // 계산기준(또는 FTP)이 바뀌었는지 본다. 바뀌었으면 새 기준을 저장하고 true.
    //   기준: -2 수동 입력 / -1 기기 프로필 / 0 Coggan / 1 Stages
    function basisChanged(cfg) {
        var now = [cfg.manualZone ? -2 : (cfg.calcZone ? cfg.calcType : -1), cfg.ftp];
        var was = null;
        try {
            was = Storage.getValue(SIG_KEY);
        } catch (ex) {
        }
        if (was instanceof Lang.Array && was.size() == 2
                && was[0] == now[0] && was[1] == now[1]) {
            return false;
        }
        try {
            Storage.setValue(SIG_KEY, now);
        } catch (ex) {
        }
        return true;
    }

    // 설정에 보여 줄 존 값 (수동 입력 칸). 계산·프로필 모드에서 지금 쓰는 값을 적어 둬
    // 설정 화면에서 내 존을 숫자로 볼 수 있고, 수동 입력으로 바꾸면 그 값에서 시작한다.
    // 달라졌을 때만 쓴다. 수동 모드에서는 사용자가 넣은 값이므로 건드리지 않는다
    const PROP_KEYS = ["Zone1maxValue", "Zone2maxValue", "Zone3maxValue",
                       "Zone4maxValue", "Zone5maxValue", "Zone6maxValue"];

    function record(b) {
        try {
            for (var i = 0; i < 6; i++) {
                if (Properties.getValue(PROP_KEYS[i]) != b[i]) {
                    Properties.setValue(PROP_KEYS[i], b[i]);
                }
            }
        } catch (ex) {
        }
    }

    // 존 경계 읽기. 설정 "파워존 계산기준" 하나로 정하고, 고른 값이 쓸 수 없으면
    // (수동 값이 뒤죽박죽이거나 프로필이 비어 있으면) FTP 계산으로 내려간다
    function loadBounds() {
        var cfg = Config.read();
        var ftp = cfg.ftp;
        ssLo = (ftp * 0.88).toNumber();
        ssHi = (ftp * 0.95).toNumber();
        nmLo = ftp * 2;
        bounds = null;
        var chg = basisChanged(cfg);

        if (cfg.manualZone && valid(cfg.manualBounds)) {
            bounds = cfg.manualBounds;
            return;
        }
        if (!cfg.calcZone) {        // 기기 사용자 프로필
            var z = profileBounds();
            if (valid(z)) {
                bounds = z;
                record(z);          // 프로필은 가민 앱에서 바뀔 수 있어 값으로 비교해 적는다
                return;
            }
        }
        // 계산기준이 수동(7)·프로필(8)인데 그 값을 못 쓴 경우 여기로 내려온다.
        // 그 번호로 표를 찾으면 범위를 벗어나므로 Coggan/Stages 로만 고른다
        var pct = (cfg.calcType == 1) ? CALC[1] : CALC[0];
        var b = new [6];
        for (var i = 0; i < 6; i++) {
            b[i] = (ftp * pct[i]).toNumber();
        }
        if (valid(b)) {
            bounds = b;
            if (chg) {              // 계산기준·FTP 가 바뀐 경우에만 다시 적는다
                record(b);
            }
        }
    }

    // 기기 사용자 프로필의 파워존 (자전거 고정). 가민은 존 7개의 경계를 주므로
    // 맨 앞 하한을 빼고 Z1~Z6 최대 6개를 쓴다
    function profileBounds() {
        try {
            if (!(UserProfile has :getPowerZones)) {
                return null;
            }
            var z = UserProfile.getPowerZones(UserProfile.HR_ZONE_SPORT_BIKING);
            if (z == null) {
                return null;
            }
            var b = null;
            if (z.size() >= 7) {
                b = [z[1], z[2], z[3], z[4], z[5], z[6]];
            } else if (z.size() == 6) {
                b = [z[0], z[1], z[2], z[3], z[4], z[5]];
            }
            if (b != null) {
                for (var i = 0; i < 6; i++) {
                    if (!(b[i] instanceof Lang.Number)) {
                        return null;    // 기기가 파워존을 안 주는 경우
                    }
                }
                return b;
            }
        } catch (ex) {
        }
        return null;
    }

    // 6개, 모두 양수, 오름차순일 때만 사용
    function valid(b) {
        if (b == null || !(b instanceof Lang.Array) || b.size() < 6) {
            return false;
        }
        for (var i = 0; i < 6; i++) {
            if (b[i] == null || b[i] <= 0) {
                return false;
            }
            if (i > 0 && b[i] <= b[i - 1]) {
                return false;
            }
        }
        return true;
    }

    // 소수 존 (예: 4.3). 파워 없으면 null. 0W 는 1.0
    function zoneOf(p) {
        if (p == null) {
            return null;
        }
        if (bounds == null) {
            loadBounds();
            if (bounds == null) {
                return null;
            }
        }
        var b = bounds;
        if (p <= b[0]) {
            var f0 = p.toFloat() / b[0];
            if (f0 > 0.99) { f0 = 0.99; }
            return 1.0 + f0;
        }
        for (var i = 1; i < 6; i++) {
            if (p <= b[i]) {
                var lo = b[i - 1];
                var span = b[i] - lo;
                var frac = (span > 0) ? (p - lo).toFloat() / span : 0.0;
                if (frac > 0.99) { frac = 0.99; }
                return (i + 1) + frac;
            }
        }
        // Z7: Z6 최대의 2배를 끝으로 봄
        var f7 = (p - b[5]).toFloat() / b[5];
        if (f7 > 0.99) { f7 = 0.99; }
        if (f7 < 0.0) { f7 = 0.0; }
        return 7.0 + f7;
    }

    // 소수 존 -> 히스토그램 칸 0..6 (Z1..Z7)
    function bucketOf(zone) {
        if (zone == null) {
            return -1;
        }
        var i = zone.toNumber() - 1;
        if (i < 0) { i = 0; }
        if (i > N - 1) { i = N - 1; }
        return i;
    }

    // 1초 파워 p 로 deltaMs 만큼 누적
    function add(p, zone, deltaMs) {
        var bucket = bucketOf(zone);
        if (bucket >= 0 && bucket < N) {
            ms[bucket] += deltaMs;
        }
        if (p >= ssLo && p <= ssHi) {
            ssMs += deltaMs;
        }
        if (p >= nmLo) {
            nmMs += deltaMs;
        }
    }

    function total() {
        var t = 0;
        for (var i = 0; i < N; i++) {
            t += ms[i];
        }
        return t;
    }

    // 존별 비율 0.0 ~ 1.0
    function ratio(i) {
        var t = total();
        return (t > 0) ? ms[i].toFloat() / t : 0.0;
    }

    function reset() {
        ms = [0, 0, 0, 0, 0, 0, 0];
        ssMs = 0;
        nmMs = 0;
        try {
            Storage.deleteValue(STORE_KEY);
        } catch (ex) {
        }
    }

    // 앱이 중간에 다시 켜져도(프로필 전환 등) 누적값을 잃지 않게 저장.
    // [타이머 ms, z1..z7 ms, 스윗스팟 ms, 200%↑ ms]
    function save(timerMs) {
        try {
            Storage.setValue(STORE_KEY, [timerMs, ms[0], ms[1], ms[2], ms[3], ms[4], ms[5], ms[6], ssMs, nmMs]);
        } catch (ex) {
        }
    }

    // 지금 타이머 시각과 맞는 저장값이면 복원. 저장된 타이머가 지금보다 크면
    // 이전 라이딩 값이므로 버린다. 복원했으면 저장된 타이머 ms, 아니면 null.
    function restore(timerMs) {
        try {
            var v = Storage.getValue(STORE_KEY);
            if (v instanceof Lang.Array && v.size() == 10 && v[0] != null
                    && v[0] > 0 && v[0] <= timerMs + 2000) {
                ms = [v[1], v[2], v[3], v[4], v[5], v[6], v[7]];
                ssMs = v[8];
                nmMs = v[9];
                return v[0];
            }
        } catch (ex) {
        }
        return null;
    }
}
