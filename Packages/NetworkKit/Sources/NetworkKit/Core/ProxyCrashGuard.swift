import Darwin
import Foundation

/// Lithe çökerse ya da zorla kapatılırsa sistem proxy'sini HEMEN geri alan bekçi.
///
/// Kirli durum dosyası yalnız bir sonraki açılışta okunuyordu; arada sistem ölü
/// porta bakıyor, tarayıcıdan güncelleyiciye her şeyin interneti kesiliyordu.
/// Bekçi, proxy ilk kez açıldığında ayrı bir oturumda başlayan küçük bir kabuk
/// sürecidir: Lithe'nin PID'ini saniyede bir yoklar, Lithe gidince kirli durum
/// dosyası hâlâ duruyorsa (yani temiz kapanmadıysa) bizim porta bakan proxy'yi
/// kapatır ve `launchctl` değişkenlerini siler. Ayrıntılı geri yükleme (önceki
/// proxy, muafiyet listesi) dosya yerinde bırakıldığı için bir sonraki açılışta
/// `recoverIfDirty` ile yapılır; bekçinin işi yalnız interneti geri getirmek.
///
/// Uygulama ikilisi değil kabuk: ikinci bir AppKit süreci menü çubuğunda ve
/// Etkinlik Monitörü'nde "Lithe" diye görünür, kabuk görünmez.
enum ProxyCrashGuard {

    /// Süreç başına bir bekçi yeter: proxy kapanıp açılsa da aynı PID beklenir.
    /// `static let` tembel ve iş parçacığı güvenli başlatılır.
    private static let armed: Void = spawn()

    /// Proxy açılmadan hemen önce çağrılır; ikinci çağrı bir şey yapmaz.
    static func arm() {
        _ = armed
    }

    /// Değerler argümanla verilir, metne gömülmez: yol tırnak içerse bile komut
    /// olarak yorumlanmaz. Adres, Lithe öldüğü an kirli durum dosyasından
    /// okunur: port yeniden denemede değişebilir.
    static let script = #"""
    pid=$1 dirty=$2 log=$3
    while kill -0 "$pid" 2>/dev/null; do sleep 1; done
    [ -f "$dirty" ] || exit 0
    host=$(/usr/bin/plutil -extract host raw -o - "$dirty" 2>/dev/null) || exit 0
    port=$(/usr/bin/plutil -extract port raw -o - "$dirty" 2>/dev/null) || exit 0
    # Yeni açılan bir Lithe kendi açılışında zaten geri alır; ona karışma.
    /usr/bin/pgrep -qx Lithe && exit 0
    ns=/usr/sbin/networksetup
    $ns -listallnetworkservices | /usr/bin/tail -n +2 | /usr/bin/sed 's/^\*//' | while IFS= read -r svc; do
      for kind in web secureweb; do
        case "$($ns -get${kind}proxy "$svc")" in
          *"Enabled: Yes"*"Server: $host"*"Port: $port"*) $ns -set${kind}proxystate "$svc" off ;;
        esac
      done
    done
    case "$(/bin/launchctl getenv https_proxy)" in
      *"$host:$port"*)
        for k in https_proxy HTTPS_PROXY http_proxy HTTP_PROXY no_proxy NO_PROXY; do
          /bin/launchctl unsetenv "$k"
        done ;;
    esac
    echo "$(/bin/date '+%Y-%m-%d %H:%M:%S') [UYARI] Lithe temiz kapanmadı; bekçi sistem proxy'sini kapattı." >> "$log"
    """#

    private static func spawn() {
        let arguments = [
            "/bin/sh", "-c", script, "lithe-proxy-guard",
            String(getpid()), Paths.dirtyState.path, Paths.appLog.path,
        ]

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Kendi oturumu: Lithe'nin süreç grubuna giden bir sinyal (Xcode'un
        // durdurması, `kill -- -pgid`) bekçiyi de götürmesin.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        for fd in [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO] {
            posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", fd == STDIN_FILENO ? O_RDONLY : O_WRONLY, 0)
        }

        var cArguments = arguments.map { strdup($0) } + [nil]
        defer { cArguments.forEach { free($0) } }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, "/bin/sh", &actions, &attributes, &cArguments, environ)
        if status == 0 {
            Log.write(.info, "Proxy bekçisi başladı (pid \(pid)).")
        } else {
            Log.write(.error, "Proxy bekçisi başlatılamadı (\(status)); çökmede proxy bir sonraki açılışa kadar açık kalabilir.")
        }
    }
}
