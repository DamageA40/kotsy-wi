#include <sys/stat.h>
#include <algorithm>
#include <QSettings>
#include <sys/time.h>
#include <QStandardPaths>
#include <fcntl.h>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <QDirIterator>
#include <QCoreApplication>
#include "osuwaveengine.h"
#include "kotsy_core.h"
#include "x11window.h"
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QBuffer>
#include <QPainter>
#include <QPainterPath>
#include <QFont>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QHttpMultiPart>
#include <QJsonValue>
#include <QRegularExpression>
#include <QTextStream>
#include <QUrl>
#include <QCryptographicHash>
#include <QThread>
#include <QDateTime>
#include <QStandardPaths>
#include <QJsonParseError>
#include <QSaveFile>
#include <deque>
#include <mutex>
#include <condition_variable>
#include <thread>
#include <memory>
#include <cstdio>
#include <unistd.h>

OsuWaveEngine::OsuWaveEngine(QObject *parent) : QObject(parent) {
    QDir().mkpath(QStringLiteral("/tmp/osuwave_covers"));
    QDir().mkpath(QDir::homePath() + QStringLiteral("/.config/cava"));
    connect(&m_pollTimer, &QTimer::timeout, this, &OsuWaveEngine::pollMpris);
    connect(&m_hotkeyTimer, &QTimer::timeout, this, &OsuWaveEngine::pollCrosshairTriggers);
    m_hotkeyTimer.setInterval(16);
    parseCrosshairHotkey();
    if (!bundledTosuPath().isEmpty()) m_tosuStatus = QStringLiteral("bundled");
    else if (!findTosuBinary().isEmpty()) m_tosuStatus = QStringLiteral("ready");
    else m_tosuStatus = QStringLiteral("missing");
    m_pollTimer.start(350);
    m_cavaRestartDebounce.setSingleShot(true);
    m_cavaRestartDebounce.setInterval(300);
    connect(&m_cavaRestartDebounce, &QTimer::timeout, this, &OsuWaveEngine::restartCavaProcess);
    m_tosuPollTimer.setInterval(250);
    connect(&m_tosuPollTimer, &QTimer::timeout, this, &OsuWaveEngine::pollTosu);
    setupDiscord();
    pollMpris();
    restartCavaProcess();
}

OsuWaveEngine::~OsuWaveEngine() {
    if (m_tosuInstallApiReply) m_tosuInstallApiReply->abort();
    if (m_tosuInstallZipReply) m_tosuInstallZipReply->abort();
    shutdownDiscord();
    stopOwnedTosu();
    if (m_cavaProc) { m_cavaProc->kill(); m_cavaProc->waitForFinished(500); }
}

QString OsuWaveEngine::normalizeKey(const QString &s) {
    QString low = s.toLower();
    low.replace(QLatin1Char('0'), QLatin1Char('o')).replace(QLatin1Char('1'), QLatin1Char('i'));
    static const QRegularExpression rx(QStringLiteral("[^a-z0-9]+"));
    return low.remove(rx);
}

namespace {
// Values intentionally mirror DiscordOp so job results can be dispatched directly.
enum DiscordOp {
    DISCORD_OP_NONE = 0,
    DISCORD_OP_MUTE = 1,
    DISCORD_OP_RESTORE = 2,
    DISCORD_OP_AUTH = 3,
};
enum class DiscordJobKind { Mute = DISCORD_OP_MUTE, Restore = DISCORD_OP_RESTORE, Authenticate = DISCORD_OP_AUTH };
struct DiscordJob {
    DiscordJobKind kind;
    QString token;
    bool originalMute = false;
    bool originalDeaf = false;
    int generation = 0;
};

}

struct DiscordRuntime {
    std::mutex mtx;
    std::condition_variable cv;
    std::deque<DiscordJob> queue;
    std::thread worker;
    bool stop = false;
    bool alive = true;
    bool acceptingResults = true;
};

static bool postDiscordResult(const std::shared_ptr<DiscordRuntime> &rt, OsuWaveEngine *engine,
                              std::function<void()> fn) {
    if (!rt || !engine) return false;
    std::lock_guard<std::mutex> lk(rt->mtx);
    if (!rt->alive || !rt->acceptingResults) return false;
    QMetaObject::invokeMethod(engine, std::move(fn), Qt::QueuedConnection);
    return true;
}

static void freeRustString(char *p) {
    if (p) kotsy_string_free(p);
}

QString OsuWaveEngine::discordMuteStatePath() const {
    QString base = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation);
    if (base.isEmpty()) base = QDir::homePath() + QStringLiteral("/.cache");
    return base + QStringLiteral("/kotsy-wi/discord-mute-state.json");
}

void OsuWaveEngine::loadDiscordMuteState() {
    QFile f(discordMuteStatePath());
    if (!f.open(QIODevice::ReadOnly)) return;
    QJsonParseError pe;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &pe);
    if (pe.error != QJsonParseError::NoError || !doc.isObject()) return;
    const QJsonObject obj = doc.object();
    if (obj.value(QStringLiteral("pendingRestore")).toBool(false)) {
        m_discordHasOriginal = true;
        m_discordOriginalMute = obj.value(QStringLiteral("originalMute")).toBool(false);
        m_discordOriginalDeaf = obj.value(QStringLiteral("originalDeaf")).toBool(false);
        m_osuDiscordMuted = true;
    }
}

void OsuWaveEngine::saveDiscordMuteState(bool originalMute, bool originalDeaf) {
    const QString path = discordMuteStatePath();
    QDir().mkpath(QFileInfo(path).absolutePath());
    const QJsonObject obj{{QStringLiteral("version"), 1},
                          {QStringLiteral("pendingRestore"), true},
                          {QStringLiteral("originalMute"), originalMute},
                          {QStringLiteral("originalDeaf"), originalDeaf}};
    QSaveFile f(path);
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

void OsuWaveEngine::clearDiscordMuteState() {
    QFile::remove(discordMuteStatePath());
}

void OsuWaveEngine::setupDiscord() {
    // Remove stale state file from the old PulseAudio/PipeWire (pactl) implementation.
    QFile::remove(QDir::homePath() + QStringLiteral("/.cache/kotsy-wi/discord-muted-streams.txt"));

    m_discord = std::make_shared<DiscordRuntime>();
    char *tok = kotsy_discord_load_token();
    if (tok) {
        m_discordToken = QString::fromUtf8(tok);
        freeRustString(tok);
    }
    m_discordAuthorized = !m_discordToken.isEmpty();
    loadDiscordMuteState();

    auto rt = m_discord;
    rt->worker = std::thread([this, rt]() {
        for (;;) {
            DiscordJob job;
            {
                std::unique_lock<std::mutex> lk(rt->mtx);
                rt->cv.wait(lk, [&]() { return rt->stop || !rt->queue.empty(); });
                if (rt->stop) return;
                job = rt->queue.front();
                rt->queue.pop_front();
            }
            if (job.kind == DiscordJobKind::Mute) {
                const QByteArray token = job.token.toUtf8();
                int32_t origMute = 0, origDeaf = 0, newMute = 0, newDeaf = 0;
                char *err = nullptr;
                int st = kotsy_discord_get_voice(token.constData(), &origMute, &origDeaf, &err);
                QString errText = err ? QString::fromUtf8(err) : QString();
                freeRustString(err);
                err = nullptr;
                if (st == KOTSY_DISCORD_OK) {
                    // Like Discord's Deafen button: headphones are muted and the
                    // microphone is muted together with them.
                    st = kotsy_discord_set_voice(token.constData(), 1, 1, &newMute, &newDeaf, &err);
                    errText = err ? QString::fromUtf8(err) : QString();
                    freeRustString(err);
                }
                if (st != KOTSY_DISCORD_OK && errText.isEmpty())
                    errText = QStringLiteral("Discord RPC error %1").arg(st);
                postDiscordResult(rt, this, [this, st, origMute, origDeaf, newMute, newDeaf, job, errText]() {
                    handleDiscordResult(static_cast<int>(DiscordJobKind::Mute), st, origMute != 0, origDeaf != 0,
                                        newMute != 0, newDeaf != 0, job.token, errText, job.generation);
                });
            } else if (job.kind == DiscordJobKind::Restore) {
                const QByteArray token = job.token.toUtf8();
                int32_t newMute = 0, newDeaf = 0;
                char *err = nullptr;
                const int st = kotsy_discord_set_voice(token.constData(), job.originalMute ? 1 : 0,
                                                       job.originalDeaf ? 1 : 0, &newMute, &newDeaf, &err);
                QString errText = err ? QString::fromUtf8(err) : QString();
                freeRustString(err);
                if (st != KOTSY_DISCORD_OK && errText.isEmpty())
                    errText = QStringLiteral("Discord RPC error %1").arg(st);
                postDiscordResult(rt, this, [this, st, job, newMute, newDeaf, errText]() {
                    handleDiscordResult(static_cast<int>(DiscordJobKind::Restore), st, job.originalMute,
                                        job.originalDeaf, newMute != 0, newDeaf != 0, job.token, errText, job.generation);
                });
            } else {
                const QByteArray token = job.token.toUtf8();
                char *err = nullptr;
                const int st = kotsy_discord_authenticate(token.constData(), &err);
                QString errText = err ? QString::fromUtf8(err) : QString();
                freeRustString(err);
                if (st != KOTSY_DISCORD_OK && errText.isEmpty())
                    errText = QStringLiteral("Discord RPC error %1").arg(st);
                postDiscordResult(rt, this, [this, st, job, errText]() {
                    handleDiscordResult(static_cast<int>(DiscordJobKind::Authenticate), st, false, false,
                                        false, false, job.token, errText, job.generation);
                });
            }
        }
    });

    if (m_discordHasOriginal) reconcileDiscordMute(true);
}

void OsuWaveEngine::shutdownDiscord() {
    if (!m_discord) return;
    auto rt = m_discord;
    {
        std::lock_guard<std::mutex> lk(rt->mtx);
        rt->stop = true;
        rt->acceptingResults = false;
        rt->queue.clear();
    }
    rt->cv.notify_all();
    if (rt->worker.joinable()) rt->worker.join();

    if ((m_discordHasOriginal || m_osuDiscordMuted) && !m_discordToken.isEmpty()) {
        const QByteArray token = m_discordToken.toUtf8();
        int32_t newMute = 0, newDeaf = 0;
        char *err = nullptr;
        const int st = kotsy_discord_set_voice(token.constData(), m_discordOriginalMute ? 1 : 0,
                                               m_discordOriginalDeaf ? 1 : 0, &newMute, &newDeaf, &err);
        freeRustString(err);
        if (st == KOTSY_DISCORD_OK) {
            m_discordHasOriginal = false;
            if (m_osuDiscordMuted) {
                m_osuDiscordMuted = false;
                emit discordMuteChanged();
            }
            clearDiscordMuteState();
        }
    }
    {
        std::lock_guard<std::mutex> lk(rt->mtx);
        rt->alive = false;
    }
    m_lastPresenceJson.clear();
    m_lastPresenceQueued = false;
    kotsy_discord_presence_shutdown();
}

QString OsuWaveEngine::discordErrorText(int status, const QString &fallback) const {
    const bool ru = (m_lang == QLatin1String("ru"));
    switch (status) {
    case KOTSY_DISCORD_ERR_NO_CLIENT:
        return ru ? QStringLiteral("Discord не запущен") : QStringLiteral("Discord is not running");
    case KOTSY_DISCORD_ERR_AUTH:
        return ru ? QStringLiteral("Нужна авторизация Discord") : QStringLiteral("Discord authorization required");
    case KOTSY_DISCORD_ERR_TIMEOUT:
        return ru ? QStringLiteral("Discord не отвечает") : QStringLiteral("Discord did not respond");
    case KOTSY_DISCORD_ERR_RPC:
        return fallback.isEmpty()
            ? (ru ? QStringLiteral("Discord отклонил запрос") : QStringLiteral("Discord rejected the request"))
            : fallback;
    default:
        return fallback.isEmpty()
            ? (ru ? QStringLiteral("Ошибка связи с Discord") : QStringLiteral("Discord IPC error"))
            : fallback;
    }
}

void OsuWaveEngine::enqueueDiscordMuteJob(int kind, const QString &token, bool originalMute, bool originalDeaf) {
    if (!m_discord) return;
    DiscordJob job;
    job.kind = kind == DISCORD_OP_MUTE ? DiscordJobKind::Mute
              : (kind == DISCORD_OP_RESTORE ? DiscordJobKind::Restore : DiscordJobKind::Authenticate);
    job.token = token;
    job.originalMute = originalMute;
    job.originalDeaf = originalDeaf;
    job.generation = kind == DISCORD_OP_AUTH ? m_discordAuthGeneration : 0;
    {
        std::lock_guard<std::mutex> lk(m_discord->mtx);
        m_discord->queue.push_back(job);
    }
    m_discord->cv.notify_one();
}

void OsuWaveEngine::reconcileDiscordMute(bool force) {
    if (!m_discord || m_discordInFlight != 0) return;
    if (!m_discordAuthorized || m_discordToken.isEmpty()) return;
    const bool want = m_muteDiscordOnOsu && m_discordDesiredMute;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (want && !m_osuDiscordMuted) {
        if (!force && m_lastDiscordAttemptMs > 0 && now - m_lastDiscordAttemptMs < 2000) return;
        m_lastDiscordAttemptMs = now;
        m_discordInFlight = DISCORD_OP_MUTE;
        enqueueDiscordMuteJob(DISCORD_OP_MUTE, m_discordToken, m_discordOriginalMute, m_discordOriginalDeaf);
    } else if (!want && (m_osuDiscordMuted || m_discordHasOriginal)) {
        if (!force && m_lastDiscordAttemptMs > 0 && now - m_lastDiscordAttemptMs < 3000) return;
        m_lastDiscordAttemptMs = now;
        m_discordInFlight = DISCORD_OP_RESTORE;
        enqueueDiscordMuteJob(DISCORD_OP_RESTORE, m_discordToken, m_discordOriginalMute, m_discordOriginalDeaf);
    }
}

void OsuWaveEngine::handleDiscordAuthFailure(const QString &error) {
    const bool wasAuthorized = m_discordAuthorized;
    const bool wasAuthorizing = m_discordAuthorizing;
    const QString msg = discordErrorText(KOTSY_DISCORD_ERR_AUTH, error);
    if (!m_discordToken.isEmpty() || wasAuthorized) {
        m_discordToken.clear();
        kotsy_discord_clear_token();
    }
    m_discordAuthorized = false;
    m_discordAuthorizing = false;
    m_discordAuthError = msg;
    if (wasAuthorized || wasAuthorizing) emit discordAuthChanged();
}

void OsuWaveEngine::handleDiscordResult(int kind, int status, bool originalMute, bool originalDeaf,
                                        bool resultMute, bool resultDeaf, const QString &token,
                                        const QString &error, int generation) {
    if (kind == static_cast<int>(DiscordJobKind::Authenticate)) {
        if (m_discordInFlight == DISCORD_OP_AUTH) m_discordInFlight = DISCORD_OP_NONE;
        if (generation != m_discordAuthGeneration) return;
        if (status == KOTSY_DISCORD_OK || status == KOTSY_DISCORD_ERR_NO_CLIENT || status == KOTSY_DISCORD_ERR_TIMEOUT) {
            m_discordToken = token;
            kotsy_discord_save_token(token.toUtf8().constData());
            m_discordAuthorized = true;
            m_discordAuthorizing = false;
            m_discordAuthError = status == KOTSY_DISCORD_OK ? QString() : discordErrorText(status, error);
            m_lastDiscordAttemptMs = 0;
            emit discordAuthChanged();
            reconcileDiscordMute(true);
        } else {
            handleDiscordAuthFailure(error);
        }
        return;
    }
    if (kind == static_cast<int>(DiscordJobKind::Mute)) {
        if (m_discordInFlight == DISCORD_OP_MUTE) m_discordInFlight = DISCORD_OP_NONE;
        if (status == KOTSY_DISCORD_OK) {
            m_discordHasOriginal = true;
            m_discordOriginalMute = originalMute;
            m_discordOriginalDeaf = originalDeaf;
            saveDiscordMuteState(originalMute, originalDeaf);
            m_lastDiscordAttemptMs = 0;
            const bool changed = !m_osuDiscordMuted;
            m_osuDiscordMuted = resultMute || resultDeaf;
            if (changed) emit discordMuteChanged();
            reconcileDiscordMute(true);
        } else if (status == KOTSY_DISCORD_ERR_AUTH) {
            handleDiscordAuthFailure(error);
        } else {
            reconcileDiscordMute(false);
        }
        return;
    }
    if (kind == static_cast<int>(DiscordJobKind::Restore)) {
        if (m_discordInFlight == DISCORD_OP_RESTORE) m_discordInFlight = DISCORD_OP_NONE;
        if (status == KOTSY_DISCORD_OK) {
            m_discordHasOriginal = false;
            clearDiscordMuteState();
            m_lastDiscordAttemptMs = 0;
            if (m_osuDiscordMuted) {
                m_osuDiscordMuted = false;
                emit discordMuteChanged();
            }
            reconcileDiscordMute(false);
        } else if (status == KOTSY_DISCORD_ERR_AUTH) {
            handleDiscordAuthFailure(error);
        } else {
            reconcileDiscordMute(false);
        }
    }
}

void OsuWaveEngine::updateDiscordMute(bool wantMute) {
    const bool changed = (m_discordDesiredMute != wantMute);
    m_discordDesiredMute = wantMute;
    reconcileDiscordMute(changed);
}

void OsuWaveEngine::setMuteDiscordOnOsu(bool v) {
    if (m_muteDiscordOnOsu == v) return;
    m_muteDiscordOnOsu = v;
    if (!v) {
        updateDiscordMute(false);
    } else {
        reconcileDiscordMute(true);
    }
    emit discordMuteChanged();
}

namespace {

bool isDiscordLabel(const QString &value) {
    const QString low = value.toLower();
    return low.contains(QLatin1String("discord")) || low.contains(QLatin1String("vesktop")) ||
           low.contains(QLatin1String("armcord")) || low.contains(QLatin1String("equibop")) ||
           low.contains(QLatin1String("legcord")) || low.contains(QLatin1String("webcord"));
}

QByteArray runCapture(const QString &program, const QStringList &args, int timeoutMs, int *exitCode = nullptr) {
    QProcess p;
    p.start(program, args);
    if (!p.waitForFinished(timeoutMs)) {
        p.kill();
        p.waitForFinished(80);
        if (exitCode) *exitCode = -1;
        return {};
    }
    if (exitCode) *exitCode = p.exitCode();
    return p.readAllStandardOutput();
}

QString findSwayNodeId(const QJsonObject &node) {
    const QString appId = node.value(QStringLiteral("app_id")).toString();
    const QJsonObject props = node.value(QStringLiteral("window_properties")).toObject();
    const QString cls = props.value(QStringLiteral("class")).toString();
    const QString title = props.value(QStringLiteral("title")).toString();
    const int id = node.value(QStringLiteral("id")).toInt(0);
    if (id > 0 && (isDiscordLabel(appId) || isDiscordLabel(cls) || isDiscordLabel(title)))
        return QString::number(id);
    for (const QString &key : {QStringLiteral("nodes"), QStringLiteral("floating_nodes")}) {
        for (const QJsonValue &v : node.value(key).toArray()) {
            const QString found = findSwayNodeId(v.toObject());
            if (!found.isEmpty()) return found;
        }
    }
    return {};
}

bool tryKwinRaiseDiscord() {
    if (!QDBusConnection::sessionBus().interface() ||
        !QDBusConnection::sessionBus().interface()->isServiceRegistered(QStringLiteral("org.kde.KWin")))
        return false;
    const QString scriptPath = QStringLiteral("/tmp/kotsy_wi_raise_discord.js");
    QFile f(scriptPath);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) return false;
    f.write(
        "var ws = workspace.windowList ? workspace.windowList() : workspace.clientList();\n"
        "var best = null;\n"
        "for (var i = 0; i < ws.length; i++) {\n"
        "  var w = ws[i];\n"
        "  var rc = String(w.resourceClass || '').toLowerCase();\n"
        "  var cap = String(w.caption || '').toLowerCase();\n"
        "  if (rc.indexOf('discord') >= 0 || rc.indexOf('vesktop') >= 0 || rc.indexOf('armcord') >= 0 ||\n"
        "      rc.indexOf('equibop') >= 0 || rc.indexOf('legcord') >= 0 || rc.indexOf('webcord') >= 0 ||\n"
        "      cap.indexOf('discord') >= 0 || cap.indexOf('vesktop') >= 0) { best = w; break; }\n"
        "}\n"
        "if (best) {\n"
        "  try { best.minimized = false; } catch (e) {}\n"
        "  try { workspace.activeWindow = best; } catch (e) {}\n"
        "  try { best.activate(); } catch (e) {}\n"
        "}\n"
    );
    f.close();
    QDBusInterface kwinScr(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting"), QStringLiteral("org.kde.kwin.Scripting"));
    if (!kwinScr.isValid()) return false;
    kwinScr.call(QStringLiteral("unloadScript"), QStringLiteral("kotsy_wi_raise_discord"));
    QDBusReply<int> id = kwinScr.call(QStringLiteral("loadScript"), scriptPath, QStringLiteral("kotsy_wi_raise_discord"));
    if (!id.isValid() || id.value() < 0) return false;
    QDBusInterface scrObj(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting/Script") + QString::number(id.value()), QStringLiteral("org.kde.kwin.Script"));
    scrObj.call(QStringLiteral("run"));
    return true;
}

bool tryHyprlandRaiseDiscord() {
    if (QStandardPaths::findExecutable(QStringLiteral("hyprctl")).isEmpty()) return false;
    int code = -1;
    const QByteArray out = runCapture(QStringLiteral("hyprctl"), {QStringLiteral("-j"), QStringLiteral("clients")}, 250, &code);
    if (code != 0) return false;
    const QJsonDocument doc = QJsonDocument::fromJson(out);
    if (!doc.isArray()) return false;
    for (const QJsonValue &v : doc.array()) {
        const QJsonObject o = v.toObject();
        if (isDiscordLabel(o.value(QStringLiteral("class")).toString()) ||
            isDiscordLabel(o.value(QStringLiteral("initialClass")).toString()) ||
            isDiscordLabel(o.value(QStringLiteral("title")).toString())) {
            const QString addr = o.value(QStringLiteral("address")).toString();
            if (addr.isEmpty()) continue;
            int rc = -1;
            runCapture(QStringLiteral("hyprctl"), {QStringLiteral("dispatch"), QStringLiteral("focuswindow"), QStringLiteral("address:") + addr}, 250, &rc);
            if (rc == 0) return true;
        }
    }
    return false;
}

bool trySwayRaiseDiscord() {
    for (const QString &tool : {QStringLiteral("swaymsg"), QStringLiteral("i3-msg")}) {
        if (QStandardPaths::findExecutable(tool).isEmpty()) continue;
        int code = -1;
        const QByteArray out = runCapture(tool, {QStringLiteral("-t"), QStringLiteral("get_tree")}, 250, &code);
        if (code != 0) continue;
        const QJsonDocument doc = QJsonDocument::fromJson(out);
        if (!doc.isObject()) continue;
        const QString id = findSwayNodeId(doc.object());
        if (id.isEmpty()) continue;
        int rc = -1;
        runCapture(tool, {QStringLiteral("-q"), QStringLiteral("[con_id=%1] focus").arg(id)}, 250, &rc);
        if (rc == 0) return true;
    }
    return false;
}

bool tryX11RaiseDiscord() {
    if (qEnvironmentVariableIsEmpty("DISPLAY")) return false;
    return kotsyX11ActivateDiscordWindow();
}

bool tryXdotoolRaiseDiscord() {
    if (QStandardPaths::findExecutable(QStringLiteral("xdotool")).isEmpty()) return false;
    for (const QString &token : {QStringLiteral("discord"), QStringLiteral("vesktop"), QStringLiteral("armcord"), QStringLiteral("equibop"), QStringLiteral("legcord")}) {
        int code = -1;
        const QByteArray out = runCapture(QStringLiteral("xdotool"), {QStringLiteral("search"), QStringLiteral("--onlyvisible"), QStringLiteral("--class"), token}, 200, &code);
        if (code != 0) continue;
        const QStringList ids = QString::fromUtf8(out).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &id : ids) {
            int rc = -1;
            runCapture(QStringLiteral("xdotool"), {QStringLiteral("windowactivate"), QStringLiteral("--sync"), id.trimmed()}, 300, &rc);
            if (rc == 0) return true;
        }
    }
    return false;
}

bool tryWmctrlRaiseDiscord() {
    if (QStandardPaths::findExecutable(QStringLiteral("wmctrl")).isEmpty()) return false;
    int code = -1;
    const QByteArray out = runCapture(QStringLiteral("wmctrl"), {QStringLiteral("-lx")}, 250, &code);
    if (code != 0) return false;
    for (const QString &line : QString::fromUtf8(out).split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const QStringList parts = line.trimmed().split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        if (parts.size() < 4) continue;
        const QString cls = parts.value(2) + QLatin1Char(' ') + parts.mid(3).join(QLatin1Char(' '));
        if (!isDiscordLabel(cls)) continue;
        int rc = -1;
        runCapture(QStringLiteral("wmctrl"), {QStringLiteral("-i"), QStringLiteral("-a"), parts.value(0)}, 250, &rc);
        if (rc == 0) return true;
    }
    return false;
}

bool tryGnomeRaiseDiscord() {
    if (QStandardPaths::findExecutable(QStringLiteral("gdbus")).isEmpty()) return false;
    const QString script = QStringLiteral(
        "var ws=global.get_window_actors().map(a=>a.meta_window);"
        "var w=ws.find(w=>/discord|vesktop|armcord|equibop|legcord|webcord/i.test((w.get_wm_class()||'')+' '+(w.get_title()||'')));"
        "if(w){w.unminimize();w.activate(global.get_current_time());}");
    int code = -1;
    const QByteArray out = runCapture(QStringLiteral("gdbus"),
        {QStringLiteral("call"), QStringLiteral("--session"), QStringLiteral("--dest"), QStringLiteral("org.gnome.Shell"),
         QStringLiteral("--object-path"), QStringLiteral("/org/gnome/Shell"), QStringLiteral("--method"),
         QStringLiteral("org.gnome.Shell.Eval"), script}, 350, &code);
    return code == 0 && out.contains("(true,");
}

bool tryKdotoolRaiseDiscord() {
    if (QStandardPaths::findExecutable(QStringLiteral("kdotool")).isEmpty()) return false;
    for (const QString &token : {QStringLiteral("discord"), QStringLiteral("vesktop")}) {
        int rc = -1;
        runCapture(QStringLiteral("kdotool"), {QStringLiteral("search"), QStringLiteral("--class"), token,
                                               QStringLiteral("windowactivate")}, 250, &rc);
        if (rc == 0) return true;
    }
    return false;
}

} // namespace

void OsuWaveEngine::raiseDiscordWindow() {
    // Universal focus path: compositor-native helpers first, then X11
    // (works under XWayland), then desktop fallbacks. No single DE required.
    if (tryHyprlandRaiseDiscord()) return;
    if (trySwayRaiseDiscord()) return;
    if (tryX11RaiseDiscord()) return;
    if (tryXdotoolRaiseDiscord()) return;
    if (tryWmctrlRaiseDiscord()) return;
    if (tryKwinRaiseDiscord()) return;
    if (tryGnomeRaiseDiscord()) return;
    tryKdotoolRaiseDiscord();
}

void OsuWaveEngine::authorizeDiscord() {
    if (m_discordAuthorizing) return;
    m_discordAuthorizing = true;
    m_discordAuthError.clear();
    const int gen = ++m_discordAuthGeneration;
    raiseDiscordWindow();
    emit discordAuthChanged();
    auto rt = m_discord;
    if (!rt) return;
    std::thread([this, rt, gen]() {
        char *code = nullptr;
        char *err = nullptr;
        const int st = kotsy_discord_authorize(&code, &err);
        const QString codeStr = code ? QString::fromUtf8(code) : QString();
        const QString errStr = err ? QString::fromUtf8(err) : QString();
        freeRustString(code);
        freeRustString(err);
        postDiscordResult(rt, this, [this, st, codeStr, errStr, gen]() {
            if (gen != m_discordAuthGeneration) return;
            if (st == KOTSY_DISCORD_OK && !codeStr.isEmpty()) {
                startDiscordTokenExchange(codeStr);
            } else {
                m_discordAuthorizing = false;
                m_discordAuthError = discordErrorText(st, errStr);
                emit discordAuthChanged();
            }
        });
    }).detach();
}

void OsuWaveEngine::startDiscordTokenExchange(const QString &code) {
    const int gen = m_discordAuthGeneration;
    QNetworkRequest req(QUrl(QStringLiteral("https://streamkit.discord.com/overlay/token")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setRawHeader("User-Agent", "kotsy-wi/1.0");
    req.setTransferTimeout(15000);
    const QJsonObject body{{QStringLiteral("code"), code}};
    QNetworkReply *reply = m_nam.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [this, reply, gen]() {
        reply->deleteLater();
        if (gen != m_discordAuthGeneration) return;
        const QByteArray data = reply->readAll();
        if (reply->error() != QNetworkReply::NoError) {
            m_discordAuthorizing = false;
            m_discordAuthError = discordErrorText(KOTSY_DISCORD_ERR_IO, reply->errorString());
            emit discordAuthChanged();
            return;
        }
        QJsonParseError pe;
        const QJsonDocument doc = QJsonDocument::fromJson(data, &pe);
        const QString token = (pe.error == QJsonParseError::NoError && doc.isObject())
            ? doc.object().value(QStringLiteral("access_token")).toString()
            : QString();
        if (token.isEmpty()) {
            m_discordAuthorizing = false;
            m_discordAuthError = discordErrorText(KOTSY_DISCORD_ERR_AUTH, QString());
            emit discordAuthChanged();
            return;
        }
        if (m_discordInFlight == DISCORD_OP_NONE) {
            m_discordInFlight = DISCORD_OP_AUTH;
            enqueueDiscordMuteJob(DISCORD_OP_AUTH, token, false, false);
        }
    });
}

void OsuWaveEngine::logoutDiscord() {
    ++m_discordAuthGeneration;
    m_discordAuthorizing = false;
    updateDiscordMute(false);
    if ((m_discordHasOriginal || m_osuDiscordMuted) && !m_discordToken.isEmpty()) {
        const QByteArray token = m_discordToken.toUtf8();
        int32_t newMute = 0, newDeaf = 0;
        char *err = nullptr;
        const int st = kotsy_discord_set_voice(token.constData(), m_discordOriginalMute ? 1 : 0,
                                               m_discordOriginalDeaf ? 1 : 0, &newMute, &newDeaf, &err);
        freeRustString(err);
        if (st == KOTSY_DISCORD_OK) {
            m_discordHasOriginal = false;
            clearDiscordMuteState();
            if (m_osuDiscordMuted) {
                m_osuDiscordMuted = false;
                emit discordMuteChanged();
            }
        }
    }
    m_discordToken.clear();
    kotsy_discord_clear_token();
    m_discordAuthorized = false;
    m_discordAuthError.clear();
    emit discordAuthChanged();
}

void OsuWaveEngine::shutdown() {
    shutdownDiscord();
}

static QVariantMap mprisPlayerProps(const QString &bus) {
    QDBusMessage msg = QDBusMessage::createMethodCall(bus, QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("GetAll"));
    msg.setArguments({QStringLiteral("org.mpris.MediaPlayer2.Player")});
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 500);
    if (reply.type() != QDBusMessage::ReplyMessage) return {};
    return qdbus_cast<QVariantMap>(reply.arguments().value(0));
}

static QString mprisPlayerIdentity(const QString &bus) {
    QDBusMessage msg = QDBusMessage::createMethodCall(bus, QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Get"));
    msg.setArguments({QStringLiteral("org.mpris.MediaPlayer2"), QStringLiteral("Identity")});
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 400);
    if (reply.type() != QDBusMessage::ReplyMessage) return {};
    return reply.arguments().value(0).toString().trimmed();
}

static QString playerProcessText(const QString &busName, QDBusConnectionInterface *iface) {
    uint pid = 0;
    static const QRegularExpression instRx(QStringLiteral("instance(\\d+)$"));
    const auto m = instRx.match(busName);
    if (m.hasMatch()) pid = m.captured(1).toUInt();
    if (pid == 0 && iface) {
        const QDBusReply<uint> reply = iface->servicePid(busName);
        if (reply.isValid()) pid = reply.value();
    }
    // Чтение /proc/<pid>/cmdline + exe и нормализация — в Rust-ядре.
    char *text = kotsy_process_text(pid, busName.toUtf8().constData());
    QString out = text ? QString::fromUtf8(text) : QString();
    if (text) kotsy_string_free(text);
    return out;
}

void OsuWaveEngine::clearPlayerState() {
    if (!m_playerBus.isEmpty() || m_title != QLatin1String("osu!wave") || !m_artist.isEmpty() ||
        !m_artUrl.isEmpty() || m_status != QLatin1String("Stopped") || m_positionSec != 0.0 ||
        m_lengthSec != 0.0 || !m_activePlayerSource.isEmpty()) {
        m_playerBus.clear();
        m_activeIsOsuWave = false;
        m_activePlayerName.clear();
        m_activePlayerSource.clear();
        m_title = QStringLiteral("osu!wave");
        m_artist.clear();
        m_artUrl.clear();
        m_trackUrl.clear();
        m_metaArtUrl.clear();
        m_rpcBookCoverUrl.clear();
        m_rpcBookMapUrl.clear();
        m_rpcBookMapLabel.clear();
        m_status = QStringLiteral("Stopped");
        m_positionSec = 0.0;
        m_lengthSec = 0.0;
        emit metadataChanged();
        emit positionChanged();
        refreshDiscordRpc();
    }
}

QString OsuWaveEngine::findBestMprisService(bool &isOsuWave, QString &identity, QString &source) {
    isOsuWave = false;
    identity.clear();
    source.clear();
    auto iface = QDBusConnection::sessionBus().interface();
    if (!iface) return {};

    QStringList names;
    for (const QString &name : iface->registeredServiceNames().value()) {
        if (name.startsWith(QLatin1String("org.mpris.MediaPlayer2.")) &&
            name != QLatin1String("org.mpris.MediaPlayer2.playerctld")) {
            names << name;
        }
    }
    names.sort();

    auto identityFor = [this](const QString &bus) {
        auto it = m_identityCache.constFind(bus);
        if (it != m_identityCache.constEnd()) return it.value();
        const QString id = mprisPlayerIdentity(bus);
        m_identityCache.insert(bus, id);
        return id;
    };

    struct PlayerInfo {
        QString bus;
        QString id;
        QString procText;
        QString title;
        QString url;
        QString artUrl;
        QString status;
        QByteArray cBus, cId, cProc, cTitle, cUrl, cArt, cStatus;
    };
    QVector<PlayerInfo> players;
    players.reserve(names.size());
    for (const QString &name : names) {
        PlayerInfo p;
        p.bus = name;
        p.id = identityFor(name);
        p.procText = playerProcessText(name, iface);
        // Метаданные нужны Rust-ядру для выбора лучшего источника.
        const QVariantMap props = mprisPlayerProps(name);
        const QVariantMap meta = qdbus_cast<QVariantMap>(props.value(QStringLiteral("Metadata")));
        p.title = meta.value(QStringLiteral("xesam:title")).toString().trimmed();
        p.url = meta.value(QStringLiteral("xesam:url")).toString().trimmed();
        p.artUrl = meta.value(QStringLiteral("mpris:artUrl")).toString().trimmed();
        p.status = props.value(QStringLiteral("PlaybackStatus")).toString();
        players.append(p);
    }

    // Выбор плеера (osu!wave > Nami > Yandex/Spotify/YouTube/SoundCloud > браузер > прочие)
    // реализован в Rust-ядре kotsy_core; здесь только C-ABI мост.
    QVector<KotsyMprisPlayer> cplayers;
    cplayers.reserve(players.size());
    for (PlayerInfo &p : players) {
        p.cBus = p.bus.toUtf8();
        p.cId = p.id.toUtf8();
        p.cProc = p.procText.toUtf8();
        p.cTitle = p.title.toUtf8();
        p.cUrl = p.url.toUtf8();
        p.cArt = p.artUrl.toUtf8();
        p.cStatus = p.status.toUtf8();
        KotsyMprisPlayer cp;
        cp.bus = p.cBus.constData();
        cp.identity = p.cId.constData();
        cp.proc_text = p.cProc.constData();
        cp.title = p.cTitle.constData();
        cp.url = p.cUrl.constData();
        cp.art_url = p.cArt.constData();
        cp.status = p.cStatus.constData();
        cplayers.append(cp);
    }
    const KotsyMprisChoice choice = kotsy_mpris_choose(cplayers.constData(), cplayers.size());
    if (choice.index < 0 || choice.index >= players.size() || choice.source == KOTSY_MPRIS_NONE)
        return {};

    const PlayerInfo &best = players.at(choice.index);
    switch (choice.source) {
    case KOTSY_MPRIS_OSU:
        isOsuWave = true;
        // Chromium exposes osu!wave's MPRIS endpoint as "osu". Do not leak
        // that implementation detail into the UI or Discord presence.
        identity = QStringLiteral("osu!wave");
        source = QStringLiteral("osu");
        break;
    case KOTSY_MPRIS_NAMI:
        identity = QStringLiteral("Nami");
        source = QStringLiteral("nami");
        break;
    case KOTSY_MPRIS_YANDEX:
        identity = QStringLiteral("Yandex Music");
        source = QStringLiteral("yandex");
        break;
    case KOTSY_MPRIS_YOUTUBE:
        identity = QStringLiteral("YouTube Music");
        source = QStringLiteral("youtube");
        break;
    case KOTSY_MPRIS_SOUNDCLOUD:
        identity = QStringLiteral("SoundCloud");
        source = QStringLiteral("soundcloud");
        break;
    case KOTSY_MPRIS_SPOTIFY:
        identity = QStringLiteral("Spotify");
        source = QStringLiteral("spotify");
        break;
    case KOTSY_MPRIS_BROWSER:
        identity = best.id;
        source = QStringLiteral("browser");
        break;
    default:
        identity = best.id;
        source = QStringLiteral("other");
        break;
    }
    return best.bus;
}

void OsuWaveEngine::configureOsuDetect(bool detectClient, bool showMap, bool autoPause) {
    m_detectOsuClient = detectClient;
    m_showOsuMap = showMap;
    m_autoPauseOnOsu = autoPause;
    m_lastOsuDetectMs = 0;
    pollOsuGame();
}


static QString findOsuSongsDir() {
    const QString home = QDir::homePath();
    const QStringList candidates = {
        home + QStringLiteral("/.local/share/osu-wine/osu!/Songs"),
        home + QStringLiteral("/.local/share/winello/osu!/Songs"),
        home + QStringLiteral("/Games/osu/drive_c/osu!/Songs"),
        home + QStringLiteral("/Games/osu!/drive_c/osu!/Songs"),
        home + QStringLiteral("/.wine/drive_c/osu!/Songs"),
        home + QStringLiteral("/.wine/drive_c/Program Files (x86)/osu!/Songs"),
        home + QStringLiteral("/.wine/drive_c/Program Files/osu!/Songs"),
        home + QStringLiteral("/osu!/Songs")
    };
    for (const QString &c : candidates) {
        if (QDir(c).exists()) return c;
    }
    return {};
}

struct ParsedOsuMap {
    QString artist;
    QString title;
    QString version;
    QString creator;
    QString bgFull;
    QString setId;
    QString beatmapId;
    QString meta;
    double durationSec = 0.0;
    double bpm = 0.0;
    int mode = 0;
    double cs = 0.0;
    double ar = 0.0;
    double od = 0.0;
    double hp = 0.0;
};

static bool parseOsuFileFull(const QString &osuPath, ParsedOsuMap &out) {
    KotsyOsuMap m;
    if (!kotsy_osu_parse_file(osuPath.toUtf8().constData(), &m)) return false;
    out.title = QString::fromUtf8(m.title ? m.title : "");
    out.artist = QString::fromUtf8(m.artist ? m.artist : "");
    out.creator = QString::fromUtf8(m.creator ? m.creator : "");
    out.version = QString::fromUtf8(m.version ? m.version : "");
    out.setId = QString::fromUtf8(m.set_id ? m.set_id : "");
    out.beatmapId = QString::fromUtf8(m.beatmap_id ? m.beatmap_id : "");
    out.meta = QString::fromUtf8(m.meta ? m.meta : "");
    out.bgFull = QString::fromUtf8(m.bg_full ? m.bg_full : "");
    out.durationSec = m.duration_sec;
    out.bpm = m.bpm;
    out.mode = m.mode;
    out.cs = m.cs;
    out.ar = m.ar;
    out.od = m.od;
    out.hp = m.hp;
    kotsy_osu_map_free(&m);
    return true;
}

void OsuWaveEngine::pollOsuGame() {
    const qint64 osuTickMs = QDateTime::currentMSecsSinceEpoch();
    if (!m_detectOsuClient && !m_showOsuMap) {
        updateDiscordMute(false);
        if (m_tosuPollTimer.isActive()) m_tosuPollTimer.stop();
        stopOwnedTosu();
        resetOsuLivePP(true);
        if (!m_osuClient.isEmpty() || !m_osuMapTitle.isEmpty() || m_osuPlaying) {
            m_osuClient.clear(); m_osuMapTitle.clear(); m_osuMapName.clear(); m_osuMapArtist.clear();
            m_osuMapDiff.clear(); m_osuMapMeta.clear(); m_osuMapArt.clear();
            m_osuPlaying = false; m_osuPosSec = 0.0; m_osuLenSec = 0.0; m_osuPlayStartMs = 0; m_lastPosTickMs = 0; m_osuPaused = false;
            emit osuStateChanged(); emit osuPosChanged();
        }
        return;
    }

    const qint64 detectNowMs = QDateTime::currentMSecsSinceEpoch();
    if (m_lastOsuDetectMs == 0 || detectNowMs - m_lastOsuDetectMs >= 700) {
        m_lastOsuDetectMs = detectNowMs;
        m_cachedOsuState = m_detector.poll();
    }
    const OsuState &st = m_cachedOsuState;
    updateDiscordMute(m_muteDiscordOnOsu && st.running && st.playing);
    if (!st.running) {
        if (m_tosuPollTimer.isActive()) m_tosuPollTimer.stop();
        if (m_osuStoppedSinceMs == 0) m_osuStoppedSinceMs = osuTickMs;
        if (osuTickMs - m_osuStoppedSinceMs > 15000) stopOwnedTosu();
        resetOsuLivePP(true);
        if (!m_osuClient.isEmpty() || !m_osuMapTitle.isEmpty() || m_osuPlaying) {
            m_osuClient.clear(); m_osuMapTitle.clear(); m_osuMapName.clear(); m_osuMapArtist.clear();
            m_osuMapDiff.clear(); m_osuMapMeta.clear(); m_osuMapArt.clear();
            m_osuPlaying = false; m_osuPosSec = 0.0; m_osuLenSec = 0.0; m_osuPlayStartMs = 0; m_lastPosTickMs = 0; m_osuPaused = false;
            m_lastWindowTitle.clear(); m_wasOsuRunning = false;
            emit osuStateChanged(); emit osuPosChanged();
        }
        return;
    }

    m_osuStoppedSinceMs = 0;
    if (m_autoPauseOnOsu && !m_wasOsuRunning && m_status == QLatin1String("Playing")) playPause();
    m_wasOsuRunning = true;
    if (m_showOsuPP) {
        if (!m_tosuPollTimer.isActive()) m_tosuPollTimer.start();
        startTosuIfNeeded();
    } else {
        if (m_tosuPollTimer.isActive()) m_tosuPollTimer.stop();
        resetOsuLivePP(true);
    }

    QString mapTitle = m_osuMapTitle, mapName = m_osuMapName, mapArtist = m_osuMapArtist;
    QString mapDiff = m_osuMapDiff, mapMeta = m_osuMapMeta, mapArt = m_osuMapArt;
    double mapLen = m_osuLenSec;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();

    if (m_showOsuMap && st.playing) {
        if (st.windowTitle != m_lastWindowTitle) {
            m_lastWindowTitle = st.windowTitle;
            m_osuPlayStartMs = nowMs; m_lastPosTickMs = nowMs; m_lastAudioSoundMs = nowMs; m_osuPaused = false;
            m_osuPosSec = 0.0;
            mapTitle.clear(); mapName.clear(); mapArtist.clear(); mapDiff.clear(); mapMeta.clear(); mapArt.clear(); mapLen = 0.0;

            char *winTitle = nullptr;
            char *winDiff = nullptr;
            const bool parsedWinTitle = kotsy_osu_parse_window_title(
                st.windowTitle.toUtf8().constData(), &winTitle, &winDiff);
            if (parsedWinTitle) {
                mapTitle = QString::fromUtf8(winTitle ? winTitle : "").trimmed();
                mapDiff = QString::fromUtf8(winDiff ? winDiff : "").trimmed();
            }
            if (winTitle) kotsy_string_free(winTitle);
            if (winDiff) kotsy_string_free(winDiff);
            if (parsedWinTitle) {
                const int sep = mapTitle.indexOf(QStringLiteral(" - "));
                if (sep > 0) {
                    mapArtist = mapTitle.left(sep).trimmed();
                    mapName = mapTitle.mid(sep + 3).trimmed();
                } else {
                    mapName = mapTitle;
                }

                if (m_cachedSongsDir.isEmpty()) m_cachedSongsDir = findOsuSongsDir();
                if (!m_cachedSongsDir.isEmpty()) {
                    if (m_songSubDirs.isEmpty() || nowMs - m_songDirsScanMs > 20000) {
                        m_songSubDirs = QDir(m_cachedSongsDir).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
                        m_songDirsScanMs = nowMs;
                    }
                    const QString keyNorm = normalizeKey(mapTitle);
                    const QString diffNorm = normalizeKey(mapDiff);
                    ParsedOsuMap best;
                    int bestScore = -1;
                    for (const QString &sub : m_songSubDirs) {
                        if (!normalizeKey(sub).contains(keyNorm.left(20))) continue;
                        QDir sDir(m_cachedSongsDir + QLatin1Char('/') + sub);
                        for (const QString &of : sDir.entryList({QStringLiteral("*.osu")}, QDir::Files)) {
                            ParsedOsuMap pm;
                            if (!parseOsuFileFull(sDir.absoluteFilePath(of), pm)) continue;
                            int score = 0;
                            const QString fullNorm = normalizeKey(pm.artist + QStringLiteral(" - ") + pm.title);
                            if (fullNorm == keyNorm) score += 100;
                            else if (fullNorm.contains(keyNorm) || keyNorm.contains(fullNorm)) score += 40;
                            const QString verNorm = normalizeKey(pm.version);
                            if (verNorm == diffNorm) score += 200;
                            else if (verNorm.contains(diffNorm) || diffNorm.contains(verNorm)) score += 20;
                            if (score > bestScore) { bestScore = score; best = pm; }
                        }
                    }
                    if (bestScore >= 0) {
                        if (!best.artist.isEmpty()) mapArtist = best.artist;
                        if (!best.title.isEmpty()) mapName = best.title;
                        if (!best.version.isEmpty()) mapDiff = best.version;
                        mapTitle = mapArtist.isEmpty() ? mapName : (mapArtist + QStringLiteral(" - ") + mapName);
                        mapMeta = best.meta;
                        mapLen = best.durationSec;
                        if (!best.bgFull.isEmpty()) mapArt = resolveCoverByVal(QUrl::fromLocalFile(best.bgFull).toString());
                        if (mapArt.isEmpty() && best.setId.toInt() > 0) mapArt = resolveCoverByVal(QStringLiteral("set:") + best.setId);
                    }
                }
            }
        } else if (m_lastPosTickMs > 0) {
            const bool isSilent = m_cavaEnabled && (m_lastAudioSoundMs > 0) && (nowMs - m_lastAudioSoundMs > 750);
            if (!isSilent) {
                m_osuPosSec += (nowMs - m_lastPosTickMs) / 1000.0;
                if (mapLen > 0.0 && m_osuPosSec > mapLen) m_osuPosSec = mapLen;
                emit osuPosChanged();
            }
            if (m_osuPaused != isSilent) {
                m_osuPaused = isSilent;
                emit osuStateChanged();
            }
        }
        m_lastPosTickMs = nowMs;
    } else {
        if (!mapTitle.isEmpty() || m_osuPlaying) {
            mapTitle.clear(); mapName.clear(); mapArtist.clear(); mapDiff.clear(); mapMeta.clear(); mapArt.clear(); mapLen = 0.0;
            m_osuPosSec = 0.0; m_osuPlayStartMs = 0; m_lastPosTickMs = 0; m_osuPaused = false; m_lastWindowTitle.clear();
            emit osuPosChanged();
        }
    }

    const QString finalClient = m_detectOsuClient ? st.clientName : QString();
    if (m_osuClient != finalClient || m_osuMapTitle != mapTitle || m_osuMapName != mapName ||
        m_osuMapArtist != mapArtist || m_osuMapDiff != mapDiff || m_osuMapMeta != mapMeta ||
        m_osuMapArt != mapArt || m_osuPlaying != st.playing || qAbs(m_osuLenSec - mapLen) > 0.1) {
        m_osuClient = finalClient; m_osuMapTitle = mapTitle; m_osuMapName = mapName;
        m_osuMapArtist = mapArtist; m_osuMapDiff = mapDiff; m_osuMapMeta = mapMeta;
        m_osuMapArt = mapArt; m_osuPlaying = st.playing; m_osuLenSec = mapLen;
        emit osuStateChanged();
    }
}

void OsuWaveEngine::pollMpris() {
    pollOsuGame();

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const QString prevBus = m_playerBus;
    const QString prevSource = m_activePlayerSource;
    const QString prevName = m_activePlayerName;
    // Если выбран не osu!wave или плеер не найден — периодически пересканируем MPRIS,
    // чтобы поймать запуск osu!wave (у него всегда высший приоритет).
    if (m_playerBus.isEmpty() || !m_activeIsOsuWave) {
        if (nowMs - m_lastMprisScanMs < 1000) {
            if (m_playerBus.isEmpty()) { refreshDiscordRpc(); pollDiscordRpcState(); return; }
        } else {
            m_lastMprisScanMs = nowMs;
            bool isOsu = false;
            QString identity, source;
            const QString best = findBestMprisService(isOsu, identity, source);
            if (best.isEmpty()) {
                clearPlayerState();
                refreshDiscordRpc();
                pollDiscordRpcState();
                return;
            }
            m_playerBus = best;
            m_activeIsOsuWave = isOsu;
            m_activePlayerName = identity;
            m_activePlayerSource = source;
        }
    }
    const QString srv = m_playerBus;
    if (srv.isEmpty()) { refreshDiscordRpc(); pollDiscordRpcState(); return; }

    auto callProps = [&srv](const QString &method, const QVariantList &args) -> QDBusMessage {
        QDBusMessage msg = QDBusMessage::createMethodCall(srv, QStringLiteral("/org/mpris/MediaPlayer2"),
                                                          QStringLiteral("org.freedesktop.DBus.Properties"), method);
        msg.setArguments(args);
        return QDBusConnection::sessionBus().call(msg, QDBus::Block, 600);
    };

    const QDBusMessage allReply = callProps(QStringLiteral("GetAll"),
        {QStringLiteral("org.mpris.MediaPlayer2.Player")});
    if (allReply.type() != QDBusMessage::ReplyMessage) {
        const QString err = allReply.errorName();
        if (err == QLatin1String("org.freedesktop.DBus.Error.ServiceUnknown") ||
            err == QLatin1String("org.freedesktop.DBus.Error.NameHasNoOwner") ||
            err == QLatin1String("org.freedesktop.DBus.Error.UnknownObject")) {
            clearPlayerState();
            m_lastMprisScanMs = 0;
        }
        refreshDiscordRpc();
        pollDiscordRpcState();
        return;
    }
    QVariantMap propsMap = qdbus_cast<QVariantMap>(allReply.arguments().value(0));
    const QString newStatus = propsMap.contains(QStringLiteral("PlaybackStatus"))
        ? propsMap.value(QStringLiteral("PlaybackStatus")).toString() : QStringLiteral("Stopped");
    double newPos = 0.0;
    if (propsMap.contains(QStringLiteral("Position"))) {
        newPos = propsMap.value(QStringLiteral("Position")).toLongLong() / 1000000.0;
    } else {
        const QDBusMessage posReply = callProps(QStringLiteral("Get"),
            {QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Position")});
        if (posReply.type() == QDBusMessage::ReplyMessage)
            newPos = posReply.arguments().value(0).toLongLong() / 1000000.0;
    }

    const QString defaultTitle = (m_activeIsOsuWave || m_activePlayerName.isEmpty())
        ? QStringLiteral("osu!wave") : m_activePlayerName;
    QString newTitle = defaultTitle, newArtist, newMetaArt, newUrl;
    double newLen = 0.0;
    if (propsMap.contains(QStringLiteral("Metadata"))) {
        const QVariantMap meta = qdbus_cast<QVariantMap>(propsMap.value(QStringLiteral("Metadata")));
        const QString t = meta.value(QStringLiteral("xesam:title")).toString().trimmed();
        if (!t.isEmpty()) newTitle = t;
        const QVariant artVar = meta.value(QStringLiteral("xesam:artist"));
        newArtist = artVar.typeId() == QMetaType::QStringList ? artVar.toStringList().join(QStringLiteral(", ")) : artVar.toString().trimmed();
        newLen = meta.value(QStringLiteral("mpris:length")).toLongLong() / 1000000.0;
        newMetaArt = meta.value(QStringLiteral("mpris:artUrl")).toString().trimmed();
        newUrl = meta.value(QStringLiteral("xesam:url")).toString().trimmed();
    }
    QString newArt;
    if (m_activeIsOsuWave) {
        newArt = resolveCover(newArtist, newTitle);
    } else if (newMetaArt.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) ||
               newMetaArt.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)) {
        // Сетевые обложки кэшируем локально: QML Image в ряде случаев не грузит https-URL
        newArt = fetchRemoteArt(newMetaArt);
        if (newArt.isEmpty()) newArt = resolveCover(newArtist, newTitle);
    } else {
        newArt = newMetaArt;
        if (newArt.isEmpty()) newArt = resolveCover(newArtist, newTitle);
    }
    QString bookCover, bookMapUrl, bookMapLabel;
    if (m_activeIsOsuWave) {
        rebuildLibraryIndex();
        const QString tN = normalizeKey(newTitle), aN = normalizeKey(newArtist);
        MapInfo info = m_byKeyInfo.value(aN + QLatin1Char('|') + tN);
        if (info.title.isEmpty()) info = m_byKeyInfo.value(tN);
        bookCover = info.coverUrl;
        bookMapUrl = info.mapUrl;
        bookMapLabel = info.version;
    }
    const bool metaDiff = (m_title != newTitle || m_artist != newArtist || m_artUrl != newArt ||
                           m_status != newStatus || qAbs(m_lengthSec - newLen) > 0.1 ||
                           prevBus != srv || prevSource != m_activePlayerSource ||
                           prevName != m_activePlayerName || m_trackUrl != newUrl ||
                           m_metaArtUrl != newMetaArt || m_rpcBookCoverUrl != bookCover ||
                           m_rpcBookMapUrl != bookMapUrl || m_rpcBookMapLabel != bookMapLabel);
    m_title = newTitle; m_artist = newArtist; m_artUrl = newArt; m_status = newStatus; m_lengthSec = newLen; m_positionSec = newPos;
    m_trackUrl = newUrl; m_metaArtUrl = newMetaArt;
    m_rpcBookCoverUrl = bookCover; m_rpcBookMapUrl = bookMapUrl; m_rpcBookMapLabel = bookMapLabel;
    if (m_rpcTsPlaying && m_rpcStartSec > 0 && newStatus == QLatin1String("Playing") && newPos > 0.5) {
        const double predicted = double(nowMs / 1000 - m_rpcStartSec);
        if (qAbs(newPos - predicted) > 5.0 && nowMs - m_rpcLastSeekAdjustMs > 5000) m_rpcSeekDirty = true;
    }
    if (metaDiff) emit metadataChanged();
    emit positionChanged();
    refreshDiscordRpc();
    if (nowMs - m_rpcStatePollMs >= 500) {
        m_rpcStatePollMs = nowMs;
        pollDiscordRpcState();
    }
}

void OsuWaveEngine::rebuildLibraryIndex() {
    const QString libPath = QDir::homePath() + QStringLiteral("/.config/beatloop/library-v1.json");
    QFileInfo fi(libPath);
    if (!fi.exists() || (fi.lastModified().toSecsSinceEpoch() == m_libMtime && !m_byKey.isEmpty())) return;
    QFile f(libPath);
    if (!f.open(QIODevice::ReadOnly)) return;
    QJsonArray tracks = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("tracks")).toArray();
    if (!tracks.isEmpty() && tracks.first().isArray()) tracks = tracks.first().toArray();
    m_byKey.clear(); m_byKeyInfo.clear(); m_byFileHash.clear(); m_coverCache.clear();
    for (const QJsonValue &v : tracks) {
        const QJsonObject tr = v.toObject();
        const QString rawTitle = tr.value(QStringLiteral("title")).toString();
        const QString rawArtist = tr.value(QStringLiteral("artist")).toString();
        const QString tN = normalizeKey(rawTitle), aN = normalizeKey(rawArtist);
        QString val = tr.value(QStringLiteral("cover")).toString();
        QString diffVer, setId, beatmapId;
        const QString mapUri = tr.value(QStringLiteral("map")).toString();
        if (!mapUri.isEmpty()) {
            const QString mapPath = QUrl(mapUri).toLocalFile();
            QFile mf(mapPath);
            if (mf.open(QIODevice::ReadOnly | QIODevice::Text)) {
                while (!mf.atEnd()) {
                    const QByteArray line = mf.readLine();
                    if (line.startsWith("Version:")) diffVer = QString::fromUtf8(line.mid(8)).trimmed();
                    else if (line.startsWith("BeatmapSetID:")) setId = QString::fromUtf8(line.mid(13)).trimmed();
                    else if (line.startsWith("BeatmapID:")) beatmapId = QString::fromUtf8(line.mid(10)).trimmed();
                    else if (line.startsWith("[Events]")) break;
                }
            }
            if (setId.toInt() <= 0) {
                // osu! song folders are usually named "<beatmapsetid> Artist - Title".
                const QString firstToken = QFileInfo(mapPath).dir().dirName().section(QLatin1Char(' '), 0, 0);
                if (firstToken.toInt() > 0) setId = firstToken;
            }
            if (!val.startsWith(QLatin1String("file://")) && setId.toInt() > 0) val = QStringLiteral("set:") + setId;
            const QString mapHash = QFileInfo(mapPath).fileName();
            QString mapUrl;
            if (beatmapId.toInt() > 0) mapUrl = QStringLiteral("https://osu.ppy.sh/b/") + beatmapId;
            else if (setId.toInt() > 0) mapUrl = QStringLiteral("https://osu.ppy.sh/beatmapsets/") + setId;
            QString coverUrl;
            if (setId.toInt() > 0) coverUrl = QStringLiteral("https://assets.ppy.sh/beatmaps/") + setId + QStringLiteral("/covers/cover@2x.jpg");
            const MapInfo info{rawTitle, rawArtist, diffVer, val, mapUrl, coverUrl};
            if (!mapHash.isEmpty()) m_byFileHash.insert(mapHash, info);
            if (!tN.isEmpty()) {
                const QString key = aN + QLatin1Char('|') + tN;
                m_byKeyInfo.insert(key, info);
                if (!m_byKeyInfo.contains(tN)) m_byKeyInfo.insert(tN, info);
            }
        }
        const QString audioUri = tr.value(QStringLiteral("audio")).toString();
        if (!audioUri.isEmpty()) {
            const QString audHash = QFileInfo(QUrl(audioUri).toLocalFile()).fileName();
            if (!audHash.isEmpty() && !m_byFileHash.contains(audHash)) m_byFileHash.insert(audHash, {rawTitle, rawArtist, diffVer, val, {}, {}});
        }
        if (!val.isEmpty() && !tN.isEmpty()) { m_byKey.insert(aN + QLatin1Char('|') + tN, val); if (!m_byKey.contains(tN)) m_byKey.insert(tN, val); }
    }
    m_libMtime = fi.lastModified().toSecsSinceEpoch();
}

QString OsuWaveEngine::resolveCoverByVal(const QString &val) {
    if (val.startsWith(QLatin1String("file://"))) {
        const QString localFile = QUrl(val).toLocalFile();
        QFile f(localFile);
        if (!f.exists()) return {};
        QString ext = (f.open(QIODevice::ReadOnly) && f.read(4).startsWith("\x89PNG")) ? QStringLiteral(".png") : QStringLiteral(".jpg");
        const QString hash = QString::fromLatin1(QCryptographicHash::hash(localFile.toUtf8(), QCryptographicHash::Md5).toHex().left(16));
        const QString link = QStringLiteral("/tmp/osuwave_covers/local_") + hash + ext;
        if (!QFile::exists(link)) QFile::link(localFile, link);
        return QUrl::fromLocalFile(link).toString();
    }
    if (val.startsWith(QLatin1String("set:"))) {
        const QString sid = val.mid(4);
        const QString dest = QStringLiteral("/tmp/osuwave_covers/set_") + sid + QStringLiteral(".jpg");
        QFileInfo fi(dest);
        if (fi.exists() && fi.size() > 2000) return QUrl::fromLocalFile(dest).toString();
        downloadBeatmapCover(sid, dest);
    }
    return {};
}

QString OsuWaveEngine::fetchRemoteArt(const QString &urlStr) {
    QDir cacheDir(QStringLiteral("/tmp/osuwave_covers"));
    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(urlStr.toUtf8(), QCryptographicHash::Md5).toHex().left(20));
    const QStringList existing = cacheDir.entryList(
        {QStringLiteral("remote_") + hash + QStringLiteral(".*")}, QDir::Files);
    for (const QString &f : existing) {
        const QString full = cacheDir.filePath(f);
        if (QFileInfo(full).size() > 1000) return QUrl::fromLocalFile(full).toString();
    }
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (m_failedArtAt.value(urlStr, 0) > nowMs - 30000) return {};
    const QString key = QStringLiteral("art:") + hash;
    if (m_activeDownloads.contains(key)) return {};
    m_activeDownloads.insert(key);
    QNetworkRequest req{QUrl(urlStr)};
    req.setHeader(QNetworkRequest::UserAgentHeader,
                  QStringLiteral("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, urlStr, hash, key]() {
        m_activeDownloads.remove(key);
        if (reply->error() == QNetworkReply::NoError) {
            const QByteArray data = reply->readAll();
            if (data.size() > 1000) {
                QString ext = QStringLiteral(".jpg");
                if (data.startsWith("\x89PNG")) ext = QStringLiteral(".png");
                else if (data.startsWith("RIFF") && data.mid(8, 4) == "WEBP") ext = QStringLiteral(".webp");
                else if (data.startsWith("GIF8")) ext = QStringLiteral(".gif");
                const QString dest = QStringLiteral("/tmp/osuwave_covers/remote_") + hash + ext;
                QFile out(dest);
                if (out.open(QIODevice::WriteOnly)) {
                    out.write(data);
                    out.close();
                    out.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
                    pollMpris();
                }
            } else {
                m_failedArtAt.insert(urlStr, QDateTime::currentMSecsSinceEpoch());
            }
        } else {
            m_failedArtAt.insert(urlStr, QDateTime::currentMSecsSinceEpoch());
        }
        reply->deleteLater();
    });
    return {};
}

QString OsuWaveEngine::resolveCover(const QString &artist, const QString &title) {
    if (title.isEmpty() || title == QLatin1String("osu!wave")) return {};
    const QString cacheKey = artist + QLatin1Char('|') + title;
    const auto cached = m_coverCache.constFind(cacheKey);
    if (cached != m_coverCache.constEnd()) return cached.value();
    rebuildLibraryIndex();
    const QString tN = normalizeKey(title), aN = normalizeKey(artist);
    QString val = m_byKey.value(aN + QLatin1Char('|') + tN);
    if (val.isEmpty()) val = m_byKey.value(tN);
    const QString resolved = resolveCoverByVal(val);
    if (!resolved.isEmpty()) m_coverCache.insert(cacheKey, resolved);
    return resolved;
}

void OsuWaveEngine::downloadBeatmapCover(const QString &setId, const QString &destPath) {
    if (m_activeDownloads.contains(setId)) return;
    m_activeDownloads.insert(setId);
    const QString host = QStringLiteral("assets.") + QStringLiteral("ppy.sh");
    QNetworkRequest req(QUrl(QStringLiteral("https://") + host + QStringLiteral("/beatmaps/") + setId + QStringLiteral("/covers/cover@2x.jpg")));
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("osuwave-kde-cpp/1.0"));
    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, setId, destPath]() {
        m_activeDownloads.remove(setId);
        if (reply->error() == QNetworkReply::NoError) {
            const QByteArray data = reply->readAll();
            if (data.size() > 2000) { QFile out(destPath); if (out.open(QIODevice::WriteOnly)) { out.write(data); out.close(); pollMpris(); } }
        }
        reply->deleteLater();
    });
}

void OsuWaveEngine::playPause() {
    const QString srv = m_playerBus;
    if (!srv.isEmpty()) QDBusInterface(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QDBusConnection::sessionBus()).call(QDBus::NoBlock, QStringLiteral("PlayPause"));
}
void OsuWaveEngine::nextTrack() {
    const QString srv = m_playerBus;
    if (srv.isEmpty()) return;
    QDBusInterface iface(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QDBusConnection::sessionBus());
    iface.call(QDBus::NoBlock, QStringLiteral("Next"));
    if (m_lengthSec > 1.0) iface.call(QDBus::NoBlock, QStringLiteral("Seek"), static_cast<qint64>((m_lengthSec - 0.25 - m_positionSec) * 1000000.0));
}
void OsuWaveEngine::previousTrack() {
    const QString srv = m_playerBus;
    if (srv.isEmpty()) return;
    QDBusInterface iface(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QDBusConnection::sessionBus());
    iface.call(QDBus::NoBlock, QStringLiteral("Previous"));
    if (m_positionSec > 0) iface.call(QDBus::NoBlock, QStringLiteral("Seek"), static_cast<qint64>(-m_positionSec * 1000000.0));
}
void OsuWaveEngine::seekTo(double seconds) {
    const QString srv = m_playerBus;
    if (!srv.isEmpty()) QDBusInterface(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QDBusConnection::sessionBus()).call(QDBus::NoBlock, QStringLiteral("Seek"), static_cast<qint64>((seconds - m_positionSec) * 1000000.0));
}

void OsuWaveEngine::writeCavaConfig(int fps) {
    const QString confPath = QDir::homePath() + QStringLiteral("/.config/cava/osuwave.conf");
    QFile f(confPath);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        QTextStream ts(&f);
        ts << "[general]\nframerate=" << fps << "\nbars=" << m_cavaBars
           << "\nautosens=1\nlower_cutoff_freq=" << m_cavaLowFreq
           << "\nhigher_cutoff_freq=" << m_cavaHighFreq << "\nsleep_timer=0\nsensitivity=" << m_cavaSens
           << "\n[input]\nmethod=pipewire\nsource=auto\nchannels=2\nautoconnect=2\n"
           << "[output]\nchannels=mono\nmethod=raw\nraw_target=/dev/stdout\ndata_format=ascii\nascii_max_range=100\n"
           << "[smoothing]\nnoise_reduction=" << m_cavaNoise << "\nmonstercat=" << (m_cavaMonstercat ? 1 : 0)
           << "\nwaves=0\n";
    }
}

void OsuWaveEngine::configureCava(bool enabled, int fps, int bars, bool monstercat, bool /*waves*/, int noise, int lowFreq, int highFreq, int sens) {
    m_cavaEnabled = enabled;
    // The waveform is presented at up to 60 FPS; higher cava rates only burn
    // CPU without a visible gain on the small visualizer.
    m_cavaFps = qBound(10, fps, 60);
    m_cavaBars = qMax(2, bars);
    m_cavaMonstercat = monstercat;
    m_cavaNoise = noise;
    m_cavaLowFreq = lowFreq;
    m_cavaHighFreq = highFreq;
    m_cavaSens = sens;
    m_cavaLowFps = false;
    m_cavaSilentSinceMs = 0;
    writeCavaConfig(m_cavaFps);
    m_cavaRestartDebounce.start();
}

void OsuWaveEngine::restartCava() {
    m_cavaRestartDebounce.stop();
    restartCavaProcess();
}

void OsuWaveEngine::restartCavaProcess() {
    if (m_cavaProc) { m_cavaProc->disconnect(this); m_cavaProc->kill(); m_cavaProc->waitForFinished(300); m_cavaProc->deleteLater(); m_cavaProc = nullptr; }
    if (!m_cavaEnabled) { if (!m_bars.isEmpty()) { m_bars.clear(); emit barsChanged(); } return; }
    m_cavaProc = new QProcess(this);
    connect(m_cavaProc, &QProcess::readyReadStandardOutput, this, &OsuWaveEngine::readCavaOutput);
    connect(m_cavaProc, &QProcess::finished, this, [this](int, QProcess::ExitStatus) { if (m_cavaEnabled) m_cavaRestartDebounce.start(); });
    m_cavaProc->start(QStringLiteral("cava"), {QStringLiteral("-p"), QDir::homePath() + QStringLiteral("/.config/cava/osuwave.conf")});
}

void OsuWaveEngine::readCavaOutput() {
    if (!m_cavaProc) return;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    QVariantList latest;
    bool hasLatest = false;
    while (m_cavaProc->canReadLine()) {
        QByteArray line = m_cavaProc->readLine().trimmed();
        if (line.endsWith(';')) line.chop(1);
        if (line.isEmpty()) continue;
        const QList<QByteArray> parts = line.split(';');
        QVariantList next; next.reserve(parts.size());
        int maxVal = 0;
        for (const QByteArray &p : parts) {
            const int v = p.toInt();
            if (v > maxVal) maxVal = v;
            next.append(v);
        }
        if (maxVal > 2) {
            m_lastAudioSoundMs = nowMs;
            m_cavaSilentSinceMs = 0;
            if (m_cavaLowFps) {
                // Появился звук — возвращаем полноценную частоту визуализации.
                m_cavaLowFps = false;
                writeCavaConfig(m_cavaFps);
                m_cavaRestartDebounce.start();
            }
        } else {
            if (m_cavaSilentSinceMs == 0) m_cavaSilentSinceMs = nowMs;
            else if (!m_cavaLowFps && m_cavaFps > 30 && nowMs - m_cavaSilentSinceMs > 2000) {
                // В тишине снижаем нагрузку cava (30 fps): волна всё равно нулевая.
                m_cavaLowFps = true;
                writeCavaConfig(30);
                m_cavaRestartDebounce.start();
            }
        }
        latest = next;
        hasLatest = true;
    }
    if (hasLatest && latest != m_bars && nowMs - m_lastBarsEmitMs >= 16) {
        m_bars = latest;
        m_lastBarsEmitMs = nowMs;
        emit barsChanged();
    }
}

namespace {

struct ProcSnapshot {
    qint64 pid = 0;
    QString comm;
    QString cmdline;
    QChar state;
    quint64 startTimeTicks = 0;
    quint64 cpuTicks = 0;
    double pssMb = 0.0;
    double rssMb = 0.0;
};

static QString procPath(qint64 pid, const QString &fileName) {
    return QStringLiteral("/proc/") + QString::number(pid) + QLatin1Char('/') + fileName;
}

static double readProcRssMb(qint64 pid) {
    QFile st(procPath(pid, QStringLiteral("status")));
    if (!st.open(QIODevice::ReadOnly)) return 0.0;
    for (const QByteArray &line : st.readAll().split('\n')) {
        if (line.startsWith("VmRSS:")) {
            const QList<QByteArray> parts = line.simplified().split(' ');
            if (parts.size() >= 2) return parts[1].toDouble() / 1024.0;
        }
    }
    return 0.0;
}

static double readProcPssMb(qint64 pid) {
    QFile f(procPath(pid, QStringLiteral("smaps_rollup")));
    if (f.open(QIODevice::ReadOnly)) {
        for (const QByteArray &line : f.readAll().split('\n')) {
            if (line.startsWith("Pss:")) {
                const QList<QByteArray> parts = line.simplified().split(' ');
                if (parts.size() >= 2) {
                    const double pssMb = parts[1].toDouble() / 1024.0;
                    if (pssMb > 0.0) return pssMb;
                }
            }
        }
    }
    return readProcRssMb(pid);
}

static bool readProcStat(qint64 pid, QString *comm, QChar *state,
                         quint64 *startTimeTicks, quint64 *cpuTicks) {
    QFile f(procPath(pid, QStringLiteral("stat")));
    if (!f.open(QIODevice::ReadOnly)) return false;
    const QByteArray data = f.readAll().trimmed();
    const int lparen = data.indexOf('(');
    const int rparen = data.lastIndexOf(')');
    if (lparen < 0 || rparen <= lparen || rparen + 2 >= data.size()) return false;

    if (comm) *comm = QString::fromLocal8Bit(data.mid(lparen + 1, rparen - lparen - 1));
    const QList<QByteArray> fields = data.mid(rparen + 2).simplified().split(' ');
    // After the closing ')': state is field 3, utime/stime are 14/15,
    // starttime is 22 in procfs, therefore indexes 0, 11, 12 and 19 here.
    if (fields.size() <= 19) return false;
    if (state) *state = fields[0].isEmpty() ? QChar() : QChar::fromLatin1(fields[0][0]);
    if (cpuTicks) *cpuTicks = fields[11].toULongLong() + fields[12].toULongLong();
    if (startTimeTicks) *startTimeTicks = fields[19].toULongLong();
    return true;
}

static bool readProcSnapshot(qint64 pid, ProcSnapshot *snapshot) {
    if (!snapshot) return false;
    ProcSnapshot result;
    result.pid = pid;
    if (!readProcStat(pid, &result.comm, &result.state,
                      &result.startTimeTicks, &result.cpuTicks)) return false;

    QFile cmdlineFile(procPath(pid, QStringLiteral("cmdline")));
    if (cmdlineFile.open(QIODevice::ReadOnly)) {
        QByteArray cmdline = cmdlineFile.readAll();
        cmdline.replace('\0', ' ');
        result.cmdline = QString::fromLocal8Bit(cmdline).simplified();
    }
    if (result.cmdline.isEmpty()) result.cmdline = result.comm;
    *snapshot = result;
    return true;
}

static bool readSystemCpuTicks(quint64 *total, quint64 *idle) {
    QFile f(QStringLiteral("/proc/stat"));
    if (!f.open(QIODevice::ReadOnly)) return false;
    const QByteArray firstLine = f.readLine();
    const QList<QByteArray> fields = firstLine.simplified().split(' ');
    if (fields.size() < 5 || fields[0] != "cpu") return false;

    // Use the eight primary counters. The last two fields (guest and
    // guest_nice) are already included in user/nice and would double-count.
    quint64 sum = 0;
    for (int i = 1; i <= 8 && i < fields.size(); ++i) sum += fields[i].toULongLong();
    if (total) *total = sum;
    if (idle) *idle = fields[4].toULongLong() + fields[5].toULongLong();
    return true;
}

static bool processMatches(const ProcSnapshot &proc, qint64 selfPid, qint64 cavaPid, qint64 tosuPid) {
    return proc.pid == selfPid || (cavaPid > 0 && proc.pid == cavaPid) ||
           (tosuPid > 0 && proc.pid == tosuPid);
}

static QString processKind(const ProcSnapshot &proc) {
    if (proc.pid == getpid()) return QStringLiteral("kotsy-wi");
    if (proc.comm == QLatin1String("cava")) return QStringLiteral("cava");
    if (proc.comm == QLatin1String("tosu")) return QStringLiteral("tosu");
    return proc.comm;
}

static QString processDisplayName(const ProcSnapshot &proc) {
    return processKind(proc);
}

static QString processColor(const QString &kind) {
    if (kind == QLatin1String("kotsy-wi")) return QStringLiteral("#38bdf8");
    if (kind == QLatin1String("kotsy-shell")) return QStringLiteral("#a855f7");
    if (kind == QLatin1String("cava")) return QStringLiteral("#10b981");
    return QStringLiteral("#ff5c93");
}

static QString processStateLabel(QChar state) {
    switch (state.toLatin1()) {
    case 'R': return QStringLiteral("running");
    case 'S': return QStringLiteral("sleeping");
    case 'D': return QStringLiteral("disk-wait");
    case 'T': case 't': return QStringLiteral("stopped");
    case 'Z': return QStringLiteral("zombie");
    case 'I': return QStringLiteral("idle");
    default: return QStringLiteral("unknown");
    }
}

} // namespace

void OsuWaveEngine::captureBaseMemory() {
    m_baseSelfMb = readProcPssMb(getpid());
}

void OsuWaveEngine::setSettingsOpen(bool open) {
    if (m_settingsOpen == open) return;
    m_settingsOpen = open;
    if (open) captureBaseMemory();
    refreshSysStats();
}

void OsuWaveEngine::refreshSysStats() {
    const bool ru = (m_lang == QLatin1String("ru"));
    const qint64 selfPid = getpid();

    QList<ProcSnapshot> matchingProcesses;
    QHash<qint64, ProcessCpuSample> currentSamples;
    QDir procDir(QStringLiteral("/proc"));
    const QStringList pidDirs = procDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot,
                                                   QDir::Name | QDir::LocaleAware);
    for (const QString &pidText : pidDirs) {
        bool ok = false;
        const qint64 pid = pidText.toLongLong(&ok);
        if (!ok || pid <= 0) continue;

        ProcSnapshot proc;
        if (!readProcSnapshot(pid, &proc)) continue;
        if (!processMatches(proc, selfPid, m_cavaProc ? m_cavaProc->processId() : 0, m_tosuProc ? m_tosuProc->processId() : 0)) continue;
        proc.pssMb = readProcPssMb(pid);
        proc.rssMb = readProcRssMb(pid);
        matchingProcesses.append(proc);
        currentSamples.insert(pid, ProcessCpuSample{proc.startTimeTicks, proc.cpuTicks});
    }

    quint64 systemTotalTicks = 0;
    quint64 systemIdleTicks = 0;
    const bool haveSystemCpu = readSystemCpuTicks(&systemTotalTicks, &systemIdleTicks);
    const bool havePreviousSystemCpu = m_prevSystemTotalTicks > 0 && systemTotalTicks >= m_prevSystemTotalTicks;
    const quint64 systemDelta = haveSystemCpu && havePreviousSystemCpu
        ? systemTotalTicks - m_prevSystemTotalTicks : 0;
    const quint64 idleDelta = haveSystemCpu && havePreviousSystemCpu && systemIdleTicks >= m_prevSystemIdleTicks
        ? systemIdleTicks - m_prevSystemIdleTicks : 0;
    m_prevSystemTotalTicks = systemTotalTicks;
    m_prevSystemIdleTicks = systemIdleTicks;

    const double systemBusyFraction = systemDelta > 0
        ? qBound(0.0, 1.0 - static_cast<double>(idleDelta) / static_cast<double>(systemDelta), 1.0)
        : 0.0;
    const double systemCpuPct = systemBusyFraction * 100.0;
    double totalRamMb = 0.0;
    double totalRssMb = 0.0;
    double trackedCpuPct = 0.0;
    for (ProcSnapshot &proc : matchingProcesses) {
        totalRamMb += qMax(0.0, proc.pssMb);
        totalRssMb += qMax(0.0, proc.rssMb);
        const auto previous = m_prevProcessSamples.constFind(proc.pid);
        if (havePreviousSystemCpu && previous != m_prevProcessSamples.constEnd() &&
            previous->startTimeTicks == proc.startTimeTicks && proc.cpuTicks >= previous->cpuTicks &&
            systemDelta > 0) {
            const double deltaTicks = static_cast<double>(proc.cpuTicks - previous->cpuTicks);
            const double processCpuPct = qBound(0.0, deltaTicks / static_cast<double>(systemDelta) * 100.0, 100.0);
            proc.cpuTicks = static_cast<quint64>(qRound64(processCpuPct * 100.0));
            trackedCpuPct += processCpuPct;
        } else {
            proc.cpuTicks = 0;
        }
    }
    m_prevProcessSamples = currentSamples;

    std::sort(matchingProcesses.begin(), matchingProcesses.end(), [](const ProcSnapshot &a, const ProcSnapshot &b) {
        if (a.pssMb != b.pssMb) return a.pssMb > b.pssMb;
        return a.pid < b.pid;
    });

    QJsonArray processArr;
    QStringList processLines;
    QJsonArray compArr;
    for (const ProcSnapshot &proc : matchingProcesses) {
        const QString kind = processKind(proc);
        const QString displayName = processDisplayName(proc);
        const double cpuPct = static_cast<double>(proc.cpuTicks) / 100.0;
        const bool active = proc.state != QLatin1Char('Z') && proc.state != QLatin1Char('T') && proc.state != QLatin1Char('t');
        const QString state = processStateLabel(proc.state);

        QJsonObject process;
        process[QStringLiteral("name")] = displayName;
        process[QStringLiteral("kind")] = kind;
        process[QStringLiteral("comm")] = proc.comm;
        process[QStringLiteral("cmdline")] = proc.cmdline;
        process[QStringLiteral("pid")] = QString::number(proc.pid);
        process[QStringLiteral("pidValue")] = static_cast<qint64>(proc.pid);
        process[QStringLiteral("state")] = state;
        process[QStringLiteral("stateCode")] = QString(proc.state);
        process[QStringLiteral("ramMb")] = QString::number(proc.pssMb, 'f', 1);
        process[QStringLiteral("ramVal")] = proc.pssMb;
        process[QStringLiteral("rssMb")] = QString::number(proc.rssMb, 'f', 1);
        process[QStringLiteral("rssVal")] = proc.rssMb;
        process[QStringLiteral("cpuPct")] = QString::number(cpuPct, 'f', 2);
        process[QStringLiteral("cpuVal")] = cpuPct;
        process[QStringLiteral("share")] = totalRamMb > 0.0 ? qBound(0.0, proc.pssMb / totalRamMb, 1.0) : 0.0;
        process[QStringLiteral("active")] = active;
        process[QStringLiteral("color")] = processColor(kind);
        processArr.append(process);

        processLines.append(QStringLiteral("• %1 (PID %2) — %3 MB PSS, %4% CPU, %5")
            .arg(displayName)
            .arg(proc.pid)
            .arg(proc.pssMb, 0, 'f', 1)
            .arg(cpuPct, 0, 'f', 2)
            .arg(ru ? (state == QLatin1String("running") ? QStringLiteral("работает") : state)
                   : state));

        QJsonObject component = process;
        component[QStringLiteral("desc")] = QStringLiteral("PID %1 • %2").arg(proc.pid).arg(proc.cmdline.left(120));
        component[QStringLiteral("ramMb")] = QString::number(proc.pssMb, 'f', 1);
        component[QStringLiteral("cpuPct")] = QString::number(cpuPct, 'f', 2);
        compArr.append(component);
    }

    // Keep the legacy text and component properties useful, but make both reflect
    // only processes actually observed in /proc; no synthetic module allocations.
    m_processListText = processLines.isEmpty()
        ? (ru ? QStringLiteral("Нет отслеживаемых процессов") : QStringLiteral("No tracked processes"))
        : processLines.join(QLatin1Char('\n'));
    m_sysProcesses = processArr.toVariantList();
    m_sysComponents = compArr.toVariantList();
    m_sysComponentsJson = QString::fromUtf8(QJsonDocument(compArr).toJson(QJsonDocument::Compact));

    QFile meminfo(QStringLiteral("/proc/meminfo"));
    double systemRamTotalMb = 0.0;
    double systemRamAvailableMb = 0.0;
    if (meminfo.open(QIODevice::ReadOnly)) {
        for (const QByteArray &line : meminfo.readAll().split('\n')) {
            const QList<QByteArray> parts = line.simplified().split(' ');
            if (parts.size() < 2) continue;
            if (parts[0] == "MemTotal:") systemRamTotalMb = parts[1].toDouble() / 1024.0;
            else if (parts[0] == "MemAvailable:") systemRamAvailableMb = parts[1].toDouble() / 1024.0;
        }
    }

    const qint64 cavaPid = (m_cavaProc && m_cavaProc->state() == QProcess::Running)
        ? m_cavaProc->processId() : 0;
    const qint64 tosuPid = (m_tosuProc && m_tosuProc->state() == QProcess::Running)
        ? m_tosuProc->processId() : 0;
    const double selfRamMb = [&]() {
        for (const ProcSnapshot &proc : matchingProcesses) if (proc.pid == selfPid) return proc.pssMb;
        return readProcPssMb(selfPid);
    }();
    const double settingsMb = (m_settingsOpen && m_baseSelfMb > 0.0)
        ? qMax(0.0, selfRamMb - m_baseSelfMb) : 0.0;

    m_sysStatsText = ru
        ? QStringLiteral("RAM: %1 МБ отслеживаемых процессов (система %2 МБ, свободно %3 МБ) | CPU: %4% системы")
            .arg(totalRamMb, 0, 'f', 1).arg(systemRamTotalMb, 0, 'f', 0)
            .arg(systemRamAvailableMb, 0, 'f', 0).arg(systemCpuPct, 0, 'f', 2)
        : QStringLiteral("RAM: %1 MB tracked processes (system %2 MB, available %3 MB) | CPU: %4% system")
            .arg(totalRamMb, 0, 'f', 1).arg(systemRamTotalMb, 0, 'f', 0)
            .arg(systemRamAvailableMb, 0, 'f', 0).arg(systemCpuPct, 0, 'f', 2);

    QJsonObject sumObj;
    sumObj[QStringLiteral("totalRam")] = QString::number(totalRamMb, 'f', 1);
    sumObj[QStringLiteral("totalCpu")] = QString::number(systemCpuPct, 'f', 2);
    sumObj[QStringLiteral("trackedCpuPct")] = QString::number(trackedCpuPct, 'f', 2);
    sumObj[QStringLiteral("trackedRssMb")] = totalRssMb;
    sumObj[QStringLiteral("totalRamMb")] = totalRamMb;
    sumObj[QStringLiteral("totalCpuPct")] = systemCpuPct;
    sumObj[QStringLiteral("systemRamMb")] = systemRamTotalMb;
    sumObj[QStringLiteral("systemRamAvailableMb")] = systemRamAvailableMb;
    sumObj[QStringLiteral("systemCpuPct")] = systemCpuPct;
    sumObj[QStringLiteral("processes")] = processArr;
    sumObj[QStringLiteral("processCount")] = processArr.size();
    sumObj[QStringLiteral("selfPid")] = QString::number(selfPid);
    sumObj[QStringLiteral("selfRamMb")] = selfRamMb;
    sumObj[QStringLiteral("settingsRamMb")] = settingsMb;
    sumObj[QStringLiteral("cavaPid")] = cavaPid > 0 ? QString::number(cavaPid) : QStringLiteral("—");
    sumObj[QStringLiteral("cavaRunning")] = cavaPid > 0;
    sumObj[QStringLiteral("cpuNormalized")] = QStringLiteral("system-wide (100% = all CPUs busy)");
    m_sysSummaryJson = QString::fromUtf8(QJsonDocument(sumObj).toJson(QJsonDocument::Compact));

    emit sysStatsChanged();
}


static int qtKeyNameToLinuxCode(const QString &k);
struct TrackedKeyItem { int code = 0; QString key; QString label; bool pressed = false; qint64 count = 0; };
static QList<TrackedKeyItem> s_trackedKeys;
static QList<qint64> s_hitTimestampsMs;
static double s_emaInMs = 0.0, s_sumInMs = 0.0;
static qint64 s_cntIn = 0;

static void rebuildTrackedKeys(const QString &json) {
    QList<TrackedKeyItem> next;
    const QJsonDocument doc = QJsonDocument::fromJson(json.toUtf8());
    if (doc.isArray()) {
        for (const QJsonValue &v : doc.array()) {
            const QJsonObject o = v.toObject();
            const QString k = o.value(QStringLiteral("key")).toString().trimmed();
            const QString lbl = o.value(QStringLiteral("label")).toString().trimmed();
            if (k.isEmpty()) continue;
            TrackedKeyItem item; item.key = k; item.label = lbl.isEmpty() ? k.toUpper() : lbl; item.code = qtKeyNameToLinuxCode(k);
            for (const auto &old : s_trackedKeys) { if (old.code == item.code) { item.count = old.count; item.pressed = old.pressed; break; } }
            next.append(item);
        }
    }
    s_trackedKeys = next;
}

static QVariantList serializeTrackedKeysList() {
    QVariantList list;
    list.reserve(s_trackedKeys.size());
    for (const auto &it : s_trackedKeys) {
        QVariantMap m;
        m.insert(QStringLiteral("key"), it.key);
        m.insert(QStringLiteral("label"), it.label);
        m.insert(QStringLiteral("pressed"), it.pressed);
        m.insert(QStringLiteral("count"), it.count);
        list.append(m);
    }
    return list;
}

static QString serializeTrackedKeys() {
    QJsonArray arr;
    for (const auto &it : s_trackedKeys) {
        QJsonObject o; o[QStringLiteral("key")] = it.key; o[QStringLiteral("label")] = it.label;
        o[QStringLiteral("pressed")] = it.pressed; o[QStringLiteral("count")] = it.count;
        arr.append(o);
    }
    return QString::fromUtf8(QJsonDocument(arr).toJson(QJsonDocument::Compact));
}

static QStringList parseTargetList(const QString &raw) {
    static const QRegularExpression rx(QStringLiteral("[,;\\n]+"));
    QStringList targets;
    for (const QString &part : raw.split(rx, Qt::SkipEmptyParts)) {
        const QString t = part.trimmed().toLower();
        if (!t.isEmpty()) targets << t;
    }
    return targets;
}

void OsuWaveEngine::parseCrosshairHotkey() {
    m_hkNeedAlt = false; m_hkNeedShift = false; m_hkNeedCtrl = false;
    m_hkMainCode = KEY_ENTER;
    for (const QString &p : m_crosshairHotkey.split(QLatin1Char('+'), Qt::SkipEmptyParts)) {
        const QString low = p.trimmed().toLower();
        if (low == QLatin1String("alt")) m_hkNeedAlt = true;
        else if (low == QLatin1String("shift")) m_hkNeedShift = true;
        else if (low == QLatin1String("ctrl") || low == QLatin1String("control")) m_hkNeedCtrl = true;
        else m_hkMainCode = qtKeyNameToLinuxCode(p);
    }
}

void OsuWaveEngine::parseCrosshairProcessList() { m_crosshairTargets = parseTargetList(m_crosshairProcessList); }
void OsuWaveEngine::parseKeysProcessList() { m_keysTargets = parseTargetList(m_keysProcessList); }

void OsuWaveEngine::parseGameMarginsJson() {
    m_gameMarginRules.clear();
    const QJsonDocument doc = QJsonDocument::fromJson(m_gameMarginsJson.toUtf8());
    if (!doc.isArray()) return;
    for (const QJsonValue &val : doc.array()) {
        const QJsonObject obj = val.toObject();
        const QString proc = obj.value(QStringLiteral("proc")).toString().trimmed().toLower();
        const int margin = obj.value(QStringLiteral("margin")).toInt(-1);
        if (!proc.isEmpty() && margin >= 0) m_gameMarginRules.append({proc, margin});
    }
}

void OsuWaveEngine::updateHotkeyTimerState() {
    const bool active = m_crosshairFeatureEnabled || m_keysFeatureEnabled || !m_gameMarginRules.isEmpty();
    if (active) {
        if (!m_hotkeyTimer.isActive()) m_hotkeyTimer.start();
    } else {
        if (m_hotkeyTimer.isActive()) m_hotkeyTimer.stop();
        if (m_rmbPressed) { m_rmbPressed = false; emit rmbPressedChanged(); }
        if (m_activeGameTopMargin != -1) { m_activeGameTopMargin = -1; emit gameMarginsChanged(); }
    }
}

void OsuWaveEngine::setKeysFeatureEnabled(bool v) {
    if (m_keysFeatureEnabled != v) { m_keysFeatureEnabled = v; if (v) rebuildTrackedKeys(m_keysBindingsJson); m_keysState = serializeTrackedKeysList();
    m_keysStateJson = serializeTrackedKeys(); updateHotkeyTimerState(); emit keysStateChanged(); }
}
void OsuWaveEngine::setKeysAlwaysActive(bool v) { if (m_keysAlwaysActive != v) { m_keysAlwaysActive = v; emit keysStateChanged(); } }
void OsuWaveEngine::setKeysProcessList(const QString &v) { if (m_keysProcessList != v) { m_keysProcessList = v; parseKeysProcessList(); emit keysStateChanged(); } }
void OsuWaveEngine::setKeysBindingsJson(const QString &v) {
    if (m_keysBindingsJson != v) { m_keysBindingsJson = v; rebuildTrackedKeys(v); m_keysState = serializeTrackedKeysList();
    m_keysStateJson = serializeTrackedKeys(); emit keysStateChanged(); }
}
void OsuWaveEngine::setKeysCountEnabled(bool v) { if (m_keysCountEnabled != v) { m_keysCountEnabled = v; emit keysStateChanged(); } }
void OsuWaveEngine::resetKeysCounts() {
    for (auto &it : s_trackedKeys) { it.count = 0; it.pressed = false; }
    s_hitTimestampsMs.clear(); s_emaInMs = 0.0; s_sumInMs = 0.0; s_cntIn = 0;
    m_keysKps = 0; m_keysInMs = 0.0; m_keysAvgMs = 0.0; m_keysState = serializeTrackedKeysList();
    m_keysStateJson = serializeTrackedKeys();
    emit keysStateChanged();
}

void OsuWaveEngine::setCrosshairFeatureEnabled(bool en) {
    if (m_crosshairFeatureEnabled != en) {
        m_crosshairFeatureEnabled = en;
        if (!en && m_crosshairAutoActive) {
            m_crosshairAutoActive = false;
            emit crosshairAutoChanged();
        }
        updateHotkeyTimerState();
        emit crosshairFeatureChanged();
    }
}

void OsuWaveEngine::setCrosshairProcessList(const QString &list) {
    if (m_crosshairProcessList != list) {
        m_crosshairProcessList = list;
        parseCrosshairProcessList();
        emit crosshairAutoChanged();
    }
}



void OsuWaveEngine::setGameMarginsJson(const QString &json) {
    if (m_gameMarginsJson != json) {
        m_gameMarginsJson = json;
        parseGameMarginsJson();
        updateHotkeyTimerState();
        emit gameMarginsChanged();
    }
}

void OsuWaveEngine::setCrosshairHotkey(const QString &hk) {
    if (m_crosshairHotkey != hk) {
        m_crosshairHotkey = hk;
        parseCrosshairHotkey();
        emit crosshairHotkeyChanged();
    }
}

static int qtKeyNameToLinuxCode(const QString &k) {
    const QString u = k.trimmed().toUpper();
    if (u.size() == 1) {
        switch (u[0].toLatin1()) {
            case 'Q': return KEY_Q; case 'W': return KEY_W; case 'E': return KEY_E; case 'R': return KEY_R;
            case 'T': return KEY_T; case 'Y': return KEY_Y; case 'U': return KEY_U; case 'I': return KEY_I;
            case 'O': return KEY_O; case 'P': return KEY_P; case 'A': return KEY_A; case 'S': return KEY_S;
            case 'D': return KEY_D; case 'F': return KEY_F; case 'G': return KEY_G; case 'H': return KEY_H;
            case 'J': return KEY_J; case 'K': return KEY_K; case 'L': return KEY_L; case 'Z': return KEY_Z;
            case 'X': return KEY_X; case 'C': return KEY_C; case 'V': return KEY_V; case 'B': return KEY_B;
            case 'N': return KEY_N; case 'M': return KEY_M;
            case '1': return KEY_1; case '2': return KEY_2; case '3': return KEY_3; case '4': return KEY_4;
            case '5': return KEY_5; case '6': return KEY_6; case '7': return KEY_7; case '8': return KEY_8;
            case '9': return KEY_9; case '0': return KEY_0;
            case ',': return KEY_COMMA; case '.': return KEY_DOT; case '/': return KEY_SLASH;
            case ';': return KEY_SEMICOLON; case '\'': return KEY_APOSTROPHE;
            case '[': return KEY_LEFTBRACE; case ']': return KEY_RIGHTBRACE;
            case '-': return KEY_MINUS; case '=': return KEY_EQUAL;
            default: break;
        }
    }
    if (u == QLatin1String("COMMA")) return KEY_COMMA;
    if (u == QLatin1String("DOT") || u == QLatin1String("PERIOD")) return KEY_DOT;
    if (u == QLatin1String("SEMICOLON")) return KEY_SEMICOLON;
    if (u == QLatin1String("SLASH")) return KEY_SLASH;
    if (u == QLatin1String("RETURN") || u == QLatin1String("ENTER")) return KEY_ENTER;
    if (u == QLatin1String("SPACE")) return KEY_SPACE;
    if (u == QLatin1String("TAB")) return KEY_TAB;
    if (u == QLatin1String("LSHIFT") || u == QLatin1String("SHIFT")) return KEY_LEFTSHIFT;
    if (u == QLatin1String("RSHIFT")) return KEY_RIGHTSHIFT;
    if (u == QLatin1String("LCTRL") || u == QLatin1String("CTRL")) return KEY_LEFTCTRL;
    if (u == QLatin1String("RCTRL")) return KEY_RIGHTCTRL;
    if (u == QLatin1String("LALT") || u == QLatin1String("ALT")) return KEY_LEFTALT;
    if (u == QLatin1String("RALT")) return KEY_RIGHTALT;
    if (u == QLatin1String("UP")) return KEY_UP;
    if (u == QLatin1String("DOWN")) return KEY_DOWN;
    if (u == QLatin1String("LEFT")) return KEY_LEFT;
    if (u == QLatin1String("RIGHT")) return KEY_RIGHT;
    if (u == QLatin1String("RETURN") || u == QLatin1String("ENTER")) return KEY_ENTER;
    if (u == QLatin1String("SPACE")) return KEY_SPACE;
    if (u == QLatin1String("TAB")) return KEY_TAB;
    if (u == QLatin1String("INSERT") || u == QLatin1String("INS")) return KEY_INSERT;
    if (u == QLatin1String("HOME")) return KEY_HOME;
    if (u == QLatin1String("END")) return KEY_END;
    if (u == QLatin1String("F1")) return KEY_F1;
    if (u == QLatin1String("F2")) return KEY_F2;
    if (u == QLatin1String("F3")) return KEY_F3;
    if (u == QLatin1String("F4")) return KEY_F4;
    if (u == QLatin1String("F5")) return KEY_F5;
    if (u == QLatin1String("F6")) return KEY_F6;
    if (u == QLatin1String("F7")) return KEY_F7;
    if (u == QLatin1String("F8")) return KEY_F8;
    if (u == QLatin1String("F9")) return KEY_F9;
    if (u == QLatin1String("F10")) return KEY_F10;
    if (u == QLatin1String("F11")) return KEY_F11;
    if (u == QLatin1String("F12")) return KEY_F12;
    if (u.size() == 1) {
        const char ch = u.at(0).toLatin1();
        static const int alphaMap[26] = {
            KEY_A, KEY_B, KEY_C, KEY_D, KEY_E, KEY_F, KEY_G, KEY_H, KEY_I, KEY_J,
            KEY_K, KEY_L, KEY_M, KEY_N, KEY_O, KEY_P, KEY_Q, KEY_R, KEY_S, KEY_T,
            KEY_U, KEY_V, KEY_W, KEY_X, KEY_Y, KEY_Z
        };
        if (ch >= 'A' && ch <= 'Z') return alphaMap[ch - 'A'];
        static const int numMap[10] = {
            KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9
        };
        if (ch >= '0' && ch <= '9') return numMap[ch - '0'];
    }
    return KEY_ENTER;
}

static bool matchPidAgainstTargets(qint64 pid, const QStringList &targets) {
    if (pid <= 1) return false;
    const QString pidStr = QString::number(pid);
    QFile commFile(QStringLiteral("/proc/") + pidStr + QStringLiteral("/comm"));
    const QString comm = commFile.open(QIODevice::ReadOnly) ? QString::fromUtf8(commFile.readAll()).trimmed().toLower() : QString();
    QFile cmdFile(QStringLiteral("/proc/") + pidStr + QStringLiteral("/cmdline"));
    const QString cmd = cmdFile.open(QIODevice::ReadOnly) ? QString::fromUtf8(cmdFile.readAll().replace('\0', ' ')).toLower() : QString();
    if (cmd.contains(QLatin1String("kotsy-wi"))) return false;
    for (const QString &t : targets) {
        if (comm == t || cmd.contains(t)) return true;
    }
    return false;
}

struct UserProcEntry {
    qint64 pid = 0;
    QString comm;
    QString cmdline;
};

static QList<UserProcEntry> collectUserProcesses() {
    QList<UserProcEntry> out;
    const uid_t myUid = getuid();
    QDir procDir(QStringLiteral("/proc"));
    for (const QString &entry : procDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        bool ok = false;
        const qint64 pid = entry.toLongLong(&ok);
        if (!ok || pid <= 1) continue;

        const QByteArray procPath = "/proc/" + entry.toLatin1();
        struct stat st;
        if (stat(procPath.constData(), &st) != 0 || st.st_uid != myUid) continue;

        UserProcEntry p;
        p.pid = pid;
        QFile commF(QString::fromLatin1(procPath) + QStringLiteral("/comm"));
        if (commF.open(QIODevice::ReadOnly)) p.comm = QString::fromUtf8(commF.readAll()).trimmed().toLower();
        QFile cmdF(QString::fromLatin1(procPath) + QStringLiteral("/cmdline"));
        if (cmdF.open(QIODevice::ReadOnly)) {
            QByteArray raw = cmdF.readAll();
            raw.replace('\0', ' ');
            p.cmdline = QString::fromUtf8(raw).trimmed().toLower();
        }
        if (!p.comm.isEmpty() || !p.cmdline.isEmpty()) out.append(p);
    }
    return out;
}

static bool matchOneInSnapshot(const QList<UserProcEntry> &procs, const QString &t) {
    for (const auto &p : procs) {
        if (p.cmdline.contains(QLatin1String("kotsy-wi")) || p.comm == QLatin1String("kotsy-wi")) continue;
        if (p.comm == t || p.comm.contains(t) || p.cmdline.contains(t)) return true;
    }
    return false;
}

static bool matchTargetsInSnapshot(const QList<UserProcEntry> &procs, const QStringList &targets) {
    for (const QString &t : targets) {
        if (matchOneInSnapshot(procs, t)) return true;
    }
    return false;
}

void OsuWaveEngine::pollCrosshairTriggers() {
    if (!m_crosshairFeatureEnabled && !m_keysFeatureEnabled && m_gameMarginRules.isEmpty()) {
        if (m_rmbPressed) { m_rmbPressed = false; emit rmbPressedChanged(); }
        if (m_activeGameTopMargin != -1) { m_activeGameTopMargin = -1; emit gameMarginsChanged(); }
        return;
    }

    // В простое опрашиваем реже; 16 мс нужны только когда оверлей реально активен.
    const bool needFast = m_crosshairAutoActive
        || (m_keysFeatureEnabled && (m_keysAlwaysActive || m_keysAutoActive));
    const int wantInterval = needFast ? 16 : 50;
    if (m_hotkeyTimer.interval() != wantInterval) m_hotkeyTimer.setInterval(wantInterval);

    static QList<int> inputFds;
    static qint64 lastScanMs = 0;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (inputFds.isEmpty() && nowMs - lastScanMs > 4000) {
        lastScanMs = nowMs;
        QDir inpDir(QStringLiteral("/dev/input"));
        for (const QString &ev : inpDir.entryList({QStringLiteral("event*")}, QDir::System)) {
            const QByteArray path = (QStringLiteral("/dev/input/") + ev).toLocal8Bit();
            int fd = open(path.constData(), O_RDONLY | O_NONBLOCK);
            if (fd >= 0) {
                unsigned long evBits = 0;
                if (ioctl(fd, EVIOCGBIT(0, sizeof(evBits)), &evBits) >= 0 && (evBits & (1 << EV_KEY))) {
                    inputFds.append(fd);
                } else {
                    close(fd);
                }
            }
        }
    }

    unsigned char keyState[KEY_MAX / 8 + 1] = {0};
    for (int i = inputFds.size() - 1; i >= 0; --i) {
        unsigned char buf[KEY_MAX / 8 + 1] = {0};
        if (ioctl(inputFds[i], EVIOCGKEY(sizeof(buf)), buf) < 0) {
            close(inputFds[i]);
            inputFds.removeAt(i);
        } else {
            for (size_t b = 0; b < sizeof(keyState); ++b) keyState[b] |= buf[b];
        }
    }

    auto isDown = [&](int code) -> bool {
        return (keyState[code / 8] & (1 << (code % 8))) != 0;
    };

    // Отслеживание правой кнопки мыши (BTN_RIGHT)
    const bool rmbNow = isDown(BTN_RIGHT);
    if (m_rmbPressed != rmbNow) {
        m_rmbPressed = rmbNow;
        emit rmbPressedChanged();
    }

    // Проверка горячей клавиши (разбор строки закеширован в parseCrosshairHotkey)
    if (!m_crosshairHotkey.trimmed().isEmpty()) {
        const bool comboDown = (!m_hkNeedAlt || isDown(KEY_LEFTALT) || isDown(KEY_RIGHTALT)) &&
                               (!m_hkNeedShift || isDown(KEY_LEFTSHIFT) || isDown(KEY_RIGHTSHIFT)) &&
                               (!m_hkNeedCtrl || isDown(KEY_LEFTCTRL) || isDown(KEY_RIGHTCTRL)) &&
                               isDown(m_hkMainCode);

        if (comboDown && !m_hotkeyWasDown) {
            emit toggleCrosshairRequested();
        }
        m_hotkeyWasDown = comboDown;
    }


    // 4. Универсальный оверлей клавиш (evdev + KPS + задержка IN/AVG)
    if (m_keysFeatureEnabled) {
        if (s_trackedKeys.isEmpty() && !m_keysBindingsJson.isEmpty()) rebuildTrackedKeys(m_keysBindingsJson);

        const bool activeNow = m_keysAlwaysActive || m_keysAutoActive;
        bool stateDirty = false;

        struct timeval tvNow;
        gettimeofday(&tvNow, nullptr);
        const double nowSec = tvNow.tv_sec + tvNow.tv_usec / 1000000.0;

        for (int fd : inputFds) {
            struct input_event ev;
            while (read(fd, &ev, sizeof(ev)) == sizeof(ev)) {
                if (ev.type == EV_KEY && (ev.value == 0 || ev.value == 1) && ev.code > 0) {
                    const double evSec = ev.time.tv_sec + ev.time.tv_usec / 1000000.0;
                    const double rawMs = qMax(0.05, (nowSec - evSec) * 1000.0);
                    if (rawMs < 120.0) {
                        s_emaInMs = (s_emaInMs <= 0.0) ? rawMs : (s_emaInMs * 0.7 + rawMs * 0.3);
                        s_sumInMs += rawMs;
                        s_cntIn++;
                    }
                    if (activeNow) {
                        for (auto &tk : s_trackedKeys) {
                            if (tk.code == ev.code) {
                                const bool down = (ev.value == 1);
                                if (down && !tk.pressed) {
                                    if (m_keysCountEnabled) tk.count++;
                                    s_hitTimestampsMs.append(nowMs);
                                }
                                if (tk.pressed != down) { tk.pressed = down; stateDirty = true; }
                            }
                        }
                    }
                }
            }
        }

        for (auto &tk : s_trackedKeys) {
            const bool down = activeNow && (tk.code > 0) && isDown(tk.code);
            if (down && !tk.pressed) {
                if (m_keysCountEnabled) tk.count++;
                s_hitTimestampsMs.append(nowMs);
            }
            if (tk.pressed != down) { tk.pressed = down; stateDirty = true; }
        }

        while (!s_hitTimestampsMs.isEmpty() && (nowMs - s_hitTimestampsMs.first() > 1000)) {
            s_hitTimestampsMs.removeFirst();
            stateDirty = true;
        }

        const int nextKps = s_hitTimestampsMs.size();
        const double nextAvg = (s_cntIn > 0) ? (s_sumInMs / s_cntIn) : 0.0;
        if (stateDirty || m_keysKps != nextKps || qAbs(m_keysInMs - s_emaInMs) > 0.05) {
            m_keysKps = nextKps;
            m_keysInMs = s_emaInMs;
            m_keysAvgMs = nextAvg;
            m_keysState = serializeTrackedKeysList();
    m_keysStateJson = serializeTrackedKeys();
            emit keysStateChanged();
        }
    }

    // Проверка фокуса окна целевого процесса (раз в ~450 мс)
    if (nowMs - m_lastFocusCheckMs < 450) return;
    m_lastFocusCheckMs = nowMs;

    const auto userProcs = collectUserProcesses();

    if (m_crosshairFeatureEnabled || !m_crosshairTargets.isEmpty()) {
        const bool focused = matchTargetsInSnapshot(userProcs, m_crosshairTargets);
        if (m_crosshairAutoActive != focused) {
            m_crosshairAutoActive = focused;
            emit crosshairAutoChanged();
        }
    }

    if (m_keysFeatureEnabled && !m_keysAlwaysActive) {
        const bool kFocused = matchTargetsInSnapshot(userProcs, m_keysTargets);
        if (m_keysAutoActive != kFocused) {
            m_keysAutoActive = kFocused;
            if (!kFocused) {
                resetKeysCounts();
            } else {
                emit keysStateChanged();
            }
        }
    }

    // 3. Проверка отступа островка для запущенных/активных игр
    int matchedMargin = -1;
    for (const GameMarginRule &rule : m_gameMarginRules) {
        if (matchOneInSnapshot(userProcs, rule.proc)) {
            matchedMargin = rule.margin;
            break;
        }
    }
    if (m_activeGameTopMargin != matchedMargin) {
        m_activeGameTopMargin = matchedMargin;
        emit gameMarginsChanged();
    }
}

void OsuWaveEngine::configureOsuPP(bool enabled) {
    setShowOsuPP(enabled);
}

void OsuWaveEngine::setShowOsuPP(bool v) {
    if (m_showOsuPP == v) return;
    m_showOsuPP = v;
    emit osuPPChanged();
    const bool detectActive = m_detectOsuClient || m_showOsuMap;
    if (v) {
        if (detectActive && m_cachedOsuState.running) {
            if (!m_tosuPollTimer.isActive()) m_tosuPollTimer.start();
            startTosuIfNeeded();
        } else if (detectActive) {
            const QString bin = findTosuBinary();
            if (bin.isEmpty()) startTosuInstall();
        }
    } else {
        m_tosuPollTimer.stop();
        stopOwnedTosu();
        resetOsuLivePP(true);
    }
}

QString OsuWaveEngine::bundledTosuPath() const {
    const QString appDir = QCoreApplication::applicationDirPath();
    const QStringList candidates = {
        appDir + QStringLiteral("/share/kotsy-wi/tosu/tosu"),
        appDir + QStringLiteral("/../share/kotsy-wi/tosu/tosu")
    };
    for (const QString &c : candidates) {
        if (QFileInfo(c).isExecutable()) return QFileInfo(c).canonicalFilePath();
    }
    return {};
}

QString OsuWaveEngine::findTosuBinary() const {
    const QString env = qEnvironmentVariable("KOTSY_WI_TOSU");
    if (!env.isEmpty() && QFileInfo(env).isExecutable()) return env;
    const QString bundled = bundledTosuPath();
    if (!bundled.isEmpty()) return bundled;
    const QStringList candidates = {
        QDir::homePath() + QStringLiteral("/.local/share/kotsy-wi/tosu/tosu"),
        QDir::homePath() + QStringLiteral("/.local/bin/tosu"),
        QDir::homePath() + QStringLiteral("/.local/share/tosu/tosu"),
        QStringLiteral("/usr/bin/tosu"),
        QStringLiteral("/usr/local/bin/tosu")
    };
    for (const QString &c : candidates) {
        if (QFileInfo(c).isExecutable()) return c;
    }
    return QStandardPaths::findExecutable(QStringLiteral("tosu"));
}

void OsuWaveEngine::updateTosuStatus(const QString &status) {
    if (m_tosuStatus == status) return;
    m_tosuStatus = status;
    emit tosuStatusChanged();
}

void OsuWaveEngine::ensureTosuConfig() {
    const QString dir = QDir::homePath() + QStringLiteral("/.config/tosu");
    QDir().mkpath(dir);
    const QString staticDir = QDir::homePath() + QStringLiteral("/.local/share/tosu/static");
    QDir().mkpath(staticDir);
    const QString path = dir + QStringLiteral("/tosu.env");
    QStringList lines;
    QFile f(path);
    if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        f.close();
    }
    auto setKey = [&lines](const QString &key, const QString &value) {
        bool found = false;
        for (QString &line : lines) {
            const QString t = line.trimmed();
            if (t.startsWith(key + QLatin1Char('='))) {
                line = key + QLatin1Char('=') + value;
                found = true;
            }
        }
        if (!found) lines << (key + QLatin1Char('=') + value);
    };
    if (lines.isEmpty()) {
        lines << QStringLiteral("ENABLE_AUTOUPDATE=false")
              << QStringLiteral("OPEN_DASHBOARD_ON_STARTUP=false")
              << QStringLiteral("CALCULATE_PP=true")
              << QStringLiteral("POLL_RATE=150")
              << QStringLiteral("SERVER_IP=127.0.0.1")
              << QStringLiteral("SERVER_PORT=24050")
              << (QStringLiteral("STATIC_FOLDER_PATH=") + staticDir);
    } else {
        setKey(QStringLiteral("OPEN_DASHBOARD_ON_STARTUP"), QStringLiteral("false"));
        setKey(QStringLiteral("ENABLE_AUTOUPDATE"), QStringLiteral("false"));
        setKey(QStringLiteral("CALCULATE_PP"), QStringLiteral("true"));
    }
    QFile out(path);
    if (out.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        out.write(lines.join(QLatin1Char('\n')).toUtf8());
        out.write("\n");
        out.close();
    }
}

void OsuWaveEngine::startTosuIfNeeded() {
    const bool detectActive = m_detectOsuClient || m_showOsuMap;
    if (!detectActive || !m_showOsuPP || !m_cachedOsuState.running) return;
    if (m_tosuProc) return;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (nowMs - m_tosuLastOkMs < 1500) return; // tosu already running externally
    if (m_tosuLastLaunchMs > 0 && nowMs - m_tosuLastLaunchMs < 12000) return;
    const QString bin = findTosuBinary();
    if (bin.isEmpty()) {
        startTosuInstall();
        return;
    }
    m_tosuLastLaunchMs = nowMs;
    ensureTosuConfig();
    if (m_tosuProc) { m_tosuProc->deleteLater(); m_tosuProc = nullptr; }
    m_tosuProc = new QProcess(this);
    m_tosuProc->setProgram(bin);
    m_tosuProc->setWorkingDirectory(QDir::homePath());
    m_tosuProc->setStandardOutputFile(QProcess::nullDevice());
    m_tosuProc->setStandardErrorFile(QProcess::nullDevice());
    connect(m_tosuProc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        if (m_tosuProc) { m_tosuProc->deleteLater(); m_tosuProc = nullptr; }
        m_tosuOwned = false;
    });
    connect(m_tosuProc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this, [this](int, QProcess::ExitStatus) {
        if (m_tosuProc) { m_tosuProc->deleteLater(); m_tosuProc = nullptr; }
        m_tosuOwned = false;
        resetOsuLivePP(true);
    });
    m_tosuProc->start();
    m_tosuOwned = true;
}

void OsuWaveEngine::startTosuInstall() {
    if (m_tosuInstalling || !findTosuBinary().isEmpty()) return;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (m_tosuInstallFailedAt > 0 && nowMs - m_tosuInstallFailedAt < 60000) return;
    m_tosuInstalling = true;
    updateTosuStatus(QStringLiteral("installing"));
    QNetworkRequest req{QUrl(QStringLiteral("https://api.github.com/repos/tosuapp/tosu/releases/latest"))};
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("kotsy-wi/1.0"));
    req.setRawHeader("Accept", "application/vnd.github+json");
    req.setTransferTimeout(15000);
    m_tosuInstallApiReply = m_nam.get(req);
    connect(m_tosuInstallApiReply, &QNetworkReply::finished, this, [this]() {
        QNetworkReply *reply = m_tosuInstallApiReply;
        m_tosuInstallApiReply = nullptr;
        if (!reply) return;
        const QByteArray data = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError &&
                        reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200;
        reply->deleteLater();
        if (!ok) {
            m_tosuInstalling = false;
            m_tosuInstallFailedAt = QDateTime::currentMSecsSinceEpoch();
            updateTosuStatus(QStringLiteral("error"));
            return;
        }
        QString downloadUrl;
        const QJsonDocument doc = QJsonDocument::fromJson(data);
        for (const QJsonValue &v : doc.object().value(QStringLiteral("assets")).toArray()) {
            const QJsonObject asset = v.toObject();
            const QString name = asset.value(QStringLiteral("name")).toString();
            if (name.startsWith(QLatin1String("tosu-linux-")) && name.endsWith(QLatin1String(".zip"))) {
                downloadUrl = asset.value(QStringLiteral("browser_download_url")).toString();
                break;
            }
        }
        if (downloadUrl.isEmpty()) {
            m_tosuInstalling = false;
            m_tosuInstallFailedAt = QDateTime::currentMSecsSinceEpoch();
            updateTosuStatus(QStringLiteral("error"));
            return;
        }
        QNetworkRequest zreq{QUrl(downloadUrl)};
        zreq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("kotsy-wi/1.0"));
        zreq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
        zreq.setTransferTimeout(120000);
        m_tosuInstallZipReply = m_nam.get(zreq);
        connect(m_tosuInstallZipReply, &QNetworkReply::finished, this, [this]() {
            QNetworkReply *zr = m_tosuInstallZipReply;
            m_tosuInstallZipReply = nullptr;
            if (!zr) return;
            const QByteArray payload = zr->readAll();
            const bool zok = zr->error() == QNetworkReply::NoError && payload.size() > 1024 * 1024;
            zr->deleteLater();
            if (!zok) {
                m_tosuInstalling = false;
                m_tosuInstallFailedAt = QDateTime::currentMSecsSinceEpoch();
                updateTosuStatus(QStringLiteral("error"));
                return;
            }
            const QString archive = QDir::tempPath() +
                QStringLiteral("/kotsy-wi-tosu-%1.zip").arg(QCoreApplication::applicationPid());
            QFile out(archive);
            if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                m_tosuInstalling = false;
                m_tosuInstallFailedAt = QDateTime::currentMSecsSinceEpoch();
                updateTosuStatus(QStringLiteral("error"));
                return;
            }
            out.write(payload);
            out.close();
            extractTosuArchive(archive);
        });
    });
}

void OsuWaveEngine::extractTosuArchive(const QString &archivePath) {
    const QString tmpDir = QDir::tempPath() +
        QStringLiteral("/kotsy-wi-tosu-extract-%1").arg(QCoreApplication::applicationPid());
    QDir(tmpDir).removeRecursively();
    QDir().mkpath(tmpDir);
    bool extracted = false;
    auto runExtractor = [&](const QString &program, const QStringList &args) {
        QProcess p;
        p.start(program, args);
        if (p.waitForFinished(30000) && p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0)
            extracted = true;
        else
            p.kill();
    };
    if (!QStandardPaths::findExecutable(QStringLiteral("unzip")).isEmpty()) {
        runExtractor(QStringLiteral("unzip"), {QStringLiteral("-o"), archivePath, QStringLiteral("-d"), tmpDir});
    } else if (!QStandardPaths::findExecutable(QStringLiteral("bsdtar")).isEmpty()) {
        runExtractor(QStringLiteral("bsdtar"), {QStringLiteral("-xf"), archivePath, QStringLiteral("-C"), tmpDir});
    } else if (!QStandardPaths::findExecutable(QStringLiteral("python3")).isEmpty()) {
        runExtractor(QStringLiteral("python3"), {QStringLiteral("-c"),
            QStringLiteral("import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])"),
            archivePath, tmpDir});
    }
    QString found;
    if (extracted) {
        QDirIterator it(tmpDir, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString path = it.next();
            const QFileInfo fi(path);
            if (fi.fileName() == QLatin1String("tosu") && fi.size() > 1024 * 1024) { found = path; break; }
            if (found.isEmpty() && fi.fileName().startsWith(QLatin1String("tosu")) && fi.size() > 1024 * 1024)
                found = path;
        }
    }
    bool installed = false;
    if (!found.isEmpty()) {
        const QString targetDir = QDir::homePath() + QStringLiteral("/.local/share/kotsy-wi/tosu");
        QDir().mkpath(targetDir);
        const QString target = targetDir + QStringLiteral("/tosu");
        QFile::remove(target);
        installed = QFile::copy(found, target);
        if (installed) {
            QFile::setPermissions(target, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner |
                                          QFileDevice::ReadGroup | QFileDevice::ExeGroup |
                                          QFileDevice::ReadOther | QFileDevice::ExeOther);
        }
    }
    QDir(tmpDir).removeRecursively();
    QFile::remove(archivePath);
    m_tosuInstalling = false;
    if (installed) {
        m_tosuInstallFailedAt = 0;
        updateTosuStatus(QStringLiteral("ready"));
        if ((m_detectOsuClient || m_showOsuMap) && m_showOsuPP && m_cachedOsuState.running)
            startTosuIfNeeded();
    } else {
        m_tosuInstallFailedAt = QDateTime::currentMSecsSinceEpoch();
        updateTosuStatus(QStringLiteral("error"));
    }
}

void OsuWaveEngine::stopOwnedTosu() {
    if (!m_tosuOwned || !m_tosuProc) return;
    QProcess *p = m_tosuProc;
    m_tosuProc = nullptr;
    m_tosuOwned = false;
    p->disconnect(this);
    p->terminate();
    if (!p->waitForFinished(350)) p->kill();
    p->deleteLater();
    m_tosuLastOkMs = 0;
}

void OsuWaveEngine::resetOsuLivePP(bool notify) {
    const bool changed = m_osuLiveActive || m_osuLivePPReady || m_osuLivePaused ||
        m_osuLivePP != 0.0 || m_osuLiveFCPP != 0.0 || m_osuLiveAcc != 0.0 ||
        m_osuLiveCombo != 0 || m_osuLiveMaxCombo != 0 || m_osuLiveScore != 0 ||
        !m_osuLiveMods.isEmpty() || m_osuLiveStars != 0.0;
    m_osuLiveActive = false;
    m_osuLivePPReady = false;
    m_osuLivePaused = false;
    m_osuLivePP = 0.0;
    m_osuLiveFCPP = 0.0;
    m_osuLiveAcc = 0.0;
    m_osuLiveCombo = 0;
    m_osuLiveMaxCombo = 0;
    m_osuLiveScore = 0;
    m_osuLiveMods.clear();
    m_osuLiveStars = 0.0;
    if (notify && changed) emit osuLivePPChanged();
}

void OsuWaveEngine::pollTosu() {
    if (!m_showOsuPP) return;
    if (m_tosuReply) return;
    QNetworkRequest req{QUrl(QStringLiteral("http://127.0.0.1:24050/json/v2"))};
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("kotsy-wi/1.0"));
    req.setTransferTimeout(1200);
    m_tosuReply = m_nam.get(req);
    connect(m_tosuReply, &QNetworkReply::finished, this, [this]() {
        QNetworkReply *reply = m_tosuReply;
        m_tosuReply = nullptr;
        if (!reply) return;
        const QByteArray data = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200;
        reply->deleteLater();
        if (ok) {
            parseTosuResponse(data);
        } else {
            const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
            if (m_tosuLastOkMs > 0 && nowMs - m_tosuLastOkMs > 2500) {
                m_tosuLastOkMs = 0;
                resetOsuLivePP(true);
            }
            if (m_cachedOsuState.running && m_showOsuPP && (m_detectOsuClient || m_showOsuMap))
                startTosuIfNeeded();
        }
    });
}

void OsuWaveEngine::parseTosuResponse(const QByteArray &data) {
    QJsonParseError err{};
    const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) return;
    const QJsonObject root = doc.object();
    // HTTP server answered, so tosu is alive even if osu! is not ready yet.
    m_tosuLastOkMs = QDateTime::currentMSecsSinceEpoch();
    if (root.contains(QStringLiteral("error"))) {
        resetOsuLivePP(true);
        return;
    }

    const QJsonObject stateObj = root.value(QStringLiteral("state")).toObject();
    const int stateNum = stateObj.value(QStringLiteral("number")).toInt(-1);
    const QString stateName = stateObj.value(QStringLiteral("name")).toString().toLower();
    const QJsonObject game = root.value(QStringLiteral("game")).toObject();
    const bool paused = game.value(QStringLiteral("paused")).toBool(false);

    const bool playing = stateNum == 2 || stateName == QLatin1String("play") ||
        stateName == QLatin1String("playing") || stateName == QLatin1String("gameplay") ||
        stateNum == 7 || stateName == QLatin1String("resultscreen") ||
        stateName == QLatin1String("result_screen") || stateName == QLatin1String("result screen");
    if (!playing) {
        resetOsuLivePP(true);
        return;
    }

    const QJsonObject play = root.value(QStringLiteral("play")).toObject();
    const QJsonObject ppObj = play.value(QStringLiteral("pp")).toObject();
    double curPp = ppObj.value(QStringLiteral("current")).toDouble(0.0);
    double fcPp = ppObj.value(QStringLiteral("fc")).toDouble(0.0);
    double acc = play.value(QStringLiteral("accuracy")).toDouble(0.0);
    const QJsonObject combo = play.value(QStringLiteral("combo")).toObject();
    int comboCur = combo.value(QStringLiteral("current")).toInt(0);
    int comboMax = combo.value(QStringLiteral("max")).toInt(0);
    int score = play.value(QStringLiteral("score")).toInt(0);
    QString mods = play.value(QStringLiteral("mods")).toObject().value(QStringLiteral("name")).toString();

    const QJsonObject results = root.value(QStringLiteral("resultsScreen")).toObject();
    if (stateNum == 7 || stateName == QLatin1String("resultscreen") ||
        stateName == QLatin1String("result_screen") || stateName == QLatin1String("result screen")) {
        const QJsonObject rpp = results.value(QStringLiteral("pp")).toObject();
        if (curPp <= 0.0) curPp = rpp.value(QStringLiteral("current")).toDouble(0.0);
        if (fcPp <= 0.0) fcPp = rpp.value(QStringLiteral("fc")).toDouble(0.0);
        if (acc <= 0.0) acc = results.value(QStringLiteral("accuracy")).toDouble(0.0);
        if (score == 0) score = results.value(QStringLiteral("score")).toInt(0);
    }

    const QJsonObject beatmap = root.value(QStringLiteral("beatmap")).toObject();
    const QJsonObject stats = beatmap.value(QStringLiteral("stats")).toObject();
    const QJsonObject stars = stats.value(QStringLiteral("stars")).toObject();
    double liveStars = stars.value(QStringLiteral("live")).toDouble(0.0);
    if (liveStars <= 0.0) liveStars = stars.value(QStringLiteral("total")).toDouble(0.0);

    const bool active = true;
    const bool ready = curPp > 0.0 || fcPp > 0.0 || acc > 0.0;
    const bool changed = m_osuLiveActive != active || m_osuLivePPReady != ready ||
        m_osuLivePaused != paused || qAbs(m_osuLivePP - curPp) > 0.0005 ||
        qAbs(m_osuLiveFCPP - fcPp) > 0.0005 || qAbs(m_osuLiveAcc - acc) > 0.001 ||
        m_osuLiveCombo != comboCur || m_osuLiveMaxCombo != comboMax ||
        m_osuLiveScore != score || m_osuLiveMods != mods ||
        qAbs(m_osuLiveStars - liveStars) > 0.001;
    m_osuLiveActive = active;
    m_osuLivePPReady = ready;
    m_osuLivePaused = paused;
    m_osuLivePP = curPp;
    m_osuLiveFCPP = fcPp;
    m_osuLiveAcc = acc;
    m_osuLiveCombo = comboCur;
    m_osuLiveMaxCombo = comboMax;
    m_osuLiveScore = score;
    m_osuLiveMods = mods;
    m_osuLiveStars = liveStars;
    if (changed) emit osuLivePPChanged();
}

static bool isHttpUrl(const QString &s) {
    return s.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) ||
           s.startsWith(QLatin1String("https://"), Qt::CaseInsensitive);
}

QString OsuWaveEngine::truncatePresenceText(const QString &s, int maxLen) {
    QString t = s.simplified();
    if (t.size() > maxLen) t = t.left(maxLen - 1) + QStringLiteral("…");
    if (t.size() == 1) t += QLatin1Char(' ');
    return t;
}

QStringList OsuWaveEngine::parseRpcOrder(const QString &json) {
    static const QStringList defaults = {QStringLiteral("title"), QStringLiteral("artist"),
                                         QStringLiteral("player"), QStringLiteral("map")};
    QStringList out;
    const QJsonDocument doc = QJsonDocument::fromJson(json.toUtf8());
    if (doc.isArray()) {
        for (const QJsonValue &v : doc.array()) {
            const QString id = v.toString();
            if (defaults.contains(id) && !out.contains(id)) out << id;
        }
    }
    for (const QString &d : defaults) if (!out.contains(d)) out << d;
    return out;
}

QString OsuWaveEngine::rpcLocalFilePath(const QString &src) const {
    const QString s = src.trimmed();
    if (s.isEmpty()) return {};
    if (s.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
        const QString p = QUrl(s).toLocalFile();
        return QFileInfo::exists(p) ? p : QString();
    }
    if (s.startsWith(QLatin1Char('/'))) return QFileInfo::exists(s) ? s : QString();
    return {};
}

void OsuWaveEngine::loadRpcImageCache() {
    if (m_rpcImageCacheLoaded) return;
    m_rpcImageCacheLoaded = true;
    QFile f(QDir::homePath() + QStringLiteral("/.cache/kotsy-wi/discord-rpc-images.json"));
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonObject obj = QJsonDocument::fromJson(f.readAll()).object();
    for (auto it = obj.constBegin(); it != obj.constEnd(); ++it) {
        if (it.value().isString()) m_rpcImageCache.insert(it.key(), it.value().toString());
    }
}

void OsuWaveEngine::saveRpcImageCache() {
    const QString dir = QDir::homePath() + QStringLiteral("/.cache/kotsy-wi");
    QDir().mkpath(dir);
    QJsonObject obj;
    for (auto it = m_rpcImageCache.constBegin(); it != m_rpcImageCache.constEnd(); ++it) obj.insert(it.key(), it.value());
    QSaveFile f(dir + QStringLiteral("/discord-rpc-images.json"));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

void OsuWaveEngine::startRpcImageUpload(const QString &cacheKey, const QString &localPath) {
    const QFileInfo fi(localPath);
    const bool ru = (m_lang == QLatin1String("ru"));
    if (!fi.exists() || !fi.isFile() || fi.size() <= 0 || fi.size() > 8 * 1024 * 1024) {
        m_rpcImageFailedAt.insert(cacheKey, QDateTime::currentMSecsSinceEpoch());
        m_discordRpcImageError = ru ? QStringLiteral("файл не найден или больше 8 МБ")
                                    : QStringLiteral("file is missing or larger than 8 MB");
        emit discordRpcChanged();
        return;
    }
    QImage source(localPath);
    if (source.isNull()) {
        m_rpcImageFailedAt.insert(cacheKey, QDateTime::currentMSecsSinceEpoch());
        m_discordRpcImageError = ru ? QStringLiteral("не удалось прочитать изображение")
                                    : QStringLiteral("cannot decode image");
        emit discordRpcChanged();
        return;
    }
    // Keep the original aspect ratio. Discord/Vesktop performs the crop in
    // the RPC card, matching the appearance of the source image. Downscale
    // large artwork and prefer JPEG when there is no transparency so the
    // upload finishes quickly and the card switches to the new track without
    // a visible delay. Upload to envs.sh: freshly uploaded catbox.moe files
    // are often rejected by Discord's media proxy for several minutes, while
    // envs.sh URLs are fetched immediately.
    const QImage scaled = (source.width() > 1024 || source.height() > 1024)
        ? source.scaled(1024, 1024, Qt::KeepAspectRatio, Qt::SmoothTransformation)
        : source;
    // Treat almost-opaque artwork as opaque: a few anti-aliased alpha pixels
    // in a PNG cover should not force a much larger PNG upload. Real icons
    // with a transparent background still stay PNG.
    bool hasAlpha = false;
    if (scaled.hasAlphaChannel()) {
        const QImage rgba = scaled.convertToFormat(QImage::Format_ARGB32);
        const qint64 total = qint64(rgba.width()) * rgba.height();
        qint64 nonOpaque = 0;
        for (int y = 0; y < rgba.height() && !hasAlpha; ++y) {
            const QRgb *row = reinterpret_cast<const QRgb *>(rgba.constScanLine(y));
            for (int x = 0; x < rgba.width(); ++x) {
                if (qAlpha(row[x]) < 255) {
                    ++nonOpaque;
                    if (nonOpaque * 100 > total) { hasAlpha = true; break; }
                }
            }
        }
    }
    const bool useJpeg = !hasAlpha;
    const QImage preview = useJpeg
        ? scaled.convertToFormat(QImage::Format_RGB888)
        : scaled.convertToFormat(QImage::Format_RGBA8888);

    auto *multi = new QHttpMultiPart(QHttpMultiPart::FormDataType);
    auto *buffer = new QBuffer(multi);
    if (!buffer->open(QIODevice::ReadWrite) || !preview.save(buffer, useJpeg ? "JPG" : "PNG", useJpeg ? 90 : -1)) {
        delete multi;
        m_rpcImageFailedAt.insert(cacheKey, QDateTime::currentMSecsSinceEpoch());
        m_discordRpcImageError = ru ? QStringLiteral("не удалось подготовить превью")
                                    : QStringLiteral("failed to prepare preview");
        emit discordRpcChanged();
        return;
    }
    buffer->seek(0);
    QHttpPart filePart;
    filePart.setHeader(QNetworkRequest::ContentDispositionHeader,
                       QVariant(useJpeg ? QStringLiteral("form-data; name=\"file\"; filename=\"kotsy-preview.jpg\"")
                                        : QStringLiteral("form-data; name=\"file\"; filename=\"kotsy-preview.png\"")));
    filePart.setHeader(QNetworkRequest::ContentTypeHeader,
                       QVariant(useJpeg ? QStringLiteral("image/jpeg") : QStringLiteral("image/png")));
    filePart.setBodyDevice(buffer);
    multi->append(filePart);
    QNetworkRequest req{QUrl(QStringLiteral("https://envs.sh"))};
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("kotsy-wi/1.0"));
    req.setTransferTimeout(30000);
    QNetworkReply *reply = m_nam.post(req, multi);
    multi->setParent(reply);
    m_rpcImageUploads.insert(cacheKey);
    m_discordRpcImageError.clear();
    emit discordRpcChanged();
    connect(reply, &QNetworkReply::finished, this, [this, reply, cacheKey]() {
        m_rpcImageUploads.remove(cacheKey);
        const QString url = QString::fromUtf8(reply->readAll()).trimmed();
        if (reply->error() == QNetworkReply::NoError && isHttpUrl(url) && url.size() <= 512) {
            m_rpcImageCache.insert(cacheKey, url);
            saveRpcImageCache();
            m_discordRpcImageError.clear();
        } else {
            m_rpcImageFailedAt.insert(cacheKey, QDateTime::currentMSecsSinceEpoch());
            const QString reason = reply->error() == QNetworkReply::NoError
                ? QStringLiteral("unexpected response from envs.sh")
                : reply->errorString();
            m_discordRpcImageError = reason;
        }
        reply->deleteLater();
        emit discordRpcChanged();
        refreshDiscordRpc();
    });
}

void OsuWaveEngine::startRpcImageDownload(const QString &cacheKey, const QString &url) {
    m_rpcImageDownloads.insert(cacheKey);
    QNetworkRequest req{QUrl(url)};
    req.setTransferTimeout(20000);
    auto *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, cacheKey]() {
        m_rpcImageDownloads.remove(cacheKey);
        const QByteArray bytes = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError && bytes.size() <= 8 * 1024 * 1024;
        reply->deleteLater();
        if (!ok) {
            m_rpcImageFailedAt.insert(cacheKey, QDateTime::currentMSecsSinceEpoch());
            m_discordRpcImageError = reply->errorString();
            emit discordRpcChanged();
            refreshDiscordRpc();
            return;
        }
        const QString tempPath = QDir::tempPath() + QStringLiteral("/kotsy-rpc-") +
            QString::fromLatin1(QCryptographicHash::hash(cacheKey.toUtf8(), QCryptographicHash::Sha256).toHex()) + QStringLiteral(".img");
        QFile file(tempPath);
        if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size()) {
            m_rpcImageFailedAt.insert(cacheKey, QDateTime::currentMSecsSinceEpoch());
            m_discordRpcImageError = QStringLiteral("cannot cache downloaded image");
            emit discordRpcChanged();
            refreshDiscordRpc();
            return;
        }
        file.close();
        startRpcImageUpload(cacheKey, tempPath);
    });
}

QString OsuWaveEngine::resolveRpcImageSource(const QString &src, bool &pending) {
    pending = false;
    const QString s = src.trimmed();
    if (s.isEmpty()) return {};
    // Bump when the upload encoding or host changes so stale URLs are not reused.
    static const QString kCachePrefix = QStringLiteral("preview-v11-art|");
    // Discord cannot access file:// paths from the local machine. Local
    // sticker/custom images are uploaded automatically; the old upload toggle
    // is kept only for config compatibility.
    loadRpcImageCache();
    if (isHttpUrl(s)) {
        const QString cacheKey = kCachePrefix + QStringLiteral("url|") + s;
        const auto cached = m_rpcImageCache.constFind(cacheKey);
        if (cached != m_rpcImageCache.constEnd()) return cached.value();
        if (m_rpcImageDownloads.contains(cacheKey) || m_rpcImageUploads.contains(cacheKey)) { pending = true; return {}; }
        if (m_rpcImageFailedAt.value(cacheKey, 0) > QDateTime::currentMSecsSinceEpoch() - 60000) return {};
        startRpcImageDownload(cacheKey, s);
        pending = true;
        return {};
    }
    const QString localPath = rpcLocalFilePath(s);
    if (localPath.isEmpty()) return {};
    const QFileInfo fi(localPath);
    const QString cacheKey = kCachePrefix + QStringLiteral("local|") + fi.absoluteFilePath() + QLatin1Char('|') + QString::number(fi.size()) + QLatin1Char('|') + QString::number(fi.lastModified().toMSecsSinceEpoch());
    const auto cached = m_rpcImageCache.constFind(cacheKey);
    if (cached != m_rpcImageCache.constEnd()) return cached.value();
    if (m_rpcImageUploads.contains(cacheKey)) { pending = true; return {}; }
    if (m_rpcImageFailedAt.value(cacheKey, 0) > QDateTime::currentMSecsSinceEpoch() - 60000) return {};
    startRpcImageUpload(cacheKey, localPath);
    pending = true;
    return {};
}

QString OsuWaveEngine::ensureRpcSourceIcon(const QString &source) {
    QString key = source.trimmed().toLower();
    static const QSet<QString> known = {
        QStringLiteral("osu"), QStringLiteral("spotify"), QStringLiteral("yandex"),
        QStringLiteral("youtube"), QStringLiteral("soundcloud"), QStringLiteral("nami"),
        QStringLiteral("browser"), QStringLiteral("other")
    };
    if (!known.contains(key)) key = QStringLiteral("other");
    const QString dir = QDir::homePath() + QStringLiteral("/.cache/kotsy-wi/discord-rpc-icons");
    const QString fileName = key == QLatin1String("osu") ? QStringLiteral("osu-wave.png")
                                                          : (key + QStringLiteral(".png"));
    const QString path = dir + QLatin1Char('/') + fileName;
    const QFileInfo existing(path);
    if (existing.exists() && existing.size() > 0) return path;
    QDir().mkpath(dir);
    if (key == QLatin1String("osu")) {
        const QImage waveIcon(QStringLiteral(":/assets/osu-wave.png"));
        if (!waveIcon.isNull()) {
            const QImage out = waveIcon.scaled(256, 256, Qt::KeepAspectRatio, Qt::SmoothTransformation)
                .convertToFormat(QImage::Format_ARGB32_Premultiplied);
            if (out.save(path, "PNG")) return path;
        }
    }

    QImage img(256, 256, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    auto fillBg = [&img, &p](const QColor &c) { p.fillRect(img.rect(), c); };
    auto drawCentered = [&p](const QString &text, const QColor &color, int px) {
        QFont f(QStringLiteral("Noto Sans"));
        f.setBold(true);
        f.setPixelSize(px);
        p.setFont(f);
        p.setPen(color);
        p.drawText(QRect(0, 0, 256, 256), Qt::AlignCenter, text);
    };

    if (key == QLatin1String("spotify")) {
        fillBg(QColor(QStringLiteral("#1db954")));
        for (int i = 0; i < 3; ++i) {
            QPainterPath wave;
            const qreal y = 92 + i * 38;
            const qreal inset = i * 16;
            wave.moveTo(52 + inset, y + 8);
            wave.quadTo(128, y - 34 + i * 6, 204 - inset, y + 14);
            QPen pen(Qt::white, 18 - i * 3, Qt::SolidLine, Qt::RoundCap);
            p.setPen(pen);
            p.setBrush(Qt::NoBrush);
            p.drawPath(wave);
        }
    } else if (key == QLatin1String("yandex")) {
        fillBg(QColor(QStringLiteral("#ffcc00")));
        drawCentered(QStringLiteral("Я"), QColor(QStringLiteral("#111111")), 156);
    } else if (key == QLatin1String("youtube")) {
        fillBg(QColor(QStringLiteral("#ff0033")));
        QPainterPath tri;
        tri.moveTo(98, 70);
        tri.lineTo(190, 128);
        tri.lineTo(98, 186);
        tri.closeSubpath();
        p.setPen(Qt::NoPen);
        p.setBrush(Qt::white);
        p.drawPath(tri);
    } else if (key == QLatin1String("soundcloud")) {
        fillBg(QColor(QStringLiteral("#ff5500")));
        p.setPen(QPen(Qt::white, 12, Qt::SolidLine, Qt::RoundCap));
        for (int i = 0; i < 5; ++i) {
            const qreal x = 54 + i * 16;
            const qreal h = 28 + (i == 0 ? 0 : (i == 1 ? 24 : 48));
            p.drawLine(QPointF(x, 190), QPointF(x, 190 - h));
        }
        p.setPen(Qt::NoPen);
        p.setBrush(Qt::white);
        p.drawEllipse(QPointF(156, 160), 44, 34);
        p.drawEllipse(QPointF(186, 142), 36, 32);
        p.drawRoundedRect(QRectF(110, 158, 94, 40), 20, 20);
    } else if (key == QLatin1String("nami")) {
        QLinearGradient g(0, 0, 256, 256);
        g.setColorAt(0.0, QColor(QStringLiteral("#7c3aed")));
        g.setColorAt(1.0, QColor(QStringLiteral("#ec4899")));
        p.fillRect(img.rect(), g);
        drawCentered(QStringLiteral("N"), Qt::white, 150);
    } else if (key == QLatin1String("osu")) {
        // Fallback drawing of the osu!wave mark (vinyl record + pink play
        // badge) used only if the bundled icon resource is unavailable.
        const QPointF center(128, 128);
        QRadialGradient vinyl(center, 124, QPointF(92, 84));
        vinyl.setColorAt(0.0, QColor(QStringLiteral("#3a3a3a")));
        vinyl.setColorAt(0.55, QColor(QStringLiteral("#161616")));
        vinyl.setColorAt(1.0, QColor(QStringLiteral("#070707")));
        p.setPen(QPen(QColor(255, 255, 255, 28), 2));
        p.setBrush(vinyl);
        p.drawEllipse(center, 124, 124);
        p.setBrush(Qt::NoBrush);
        p.setPen(QPen(QColor(255, 255, 255, 16), 1.5));
        for (int r = 44; r <= 116; r += 12) p.drawEllipse(center, r, r);
        QLinearGradient shine(40, 170, 215, 45);
        shine.setColorAt(0.0, QColor(255, 255, 255, 0));
        shine.setColorAt(0.45, QColor(255, 255, 255, 55));
        shine.setColorAt(0.55, QColor(255, 255, 255, 55));
        shine.setColorAt(1.0, QColor(255, 255, 255, 0));
        p.setPen(QPen(QBrush(shine), 22, Qt::SolidLine, Qt::RoundCap));
        p.drawLine(QPointF(63, 195), QPointF(193, 61));
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(QStringLiteral("#f0006e")));
        p.drawEllipse(center, 54, 54);
        QPainterPath play;
        play.moveTo(111, 97);
        play.lineTo(164, 128);
        play.lineTo(111, 159);
        play.closeSubpath();
        p.setBrush(Qt::white);
        p.drawPath(play);
    } else if (key == QLatin1String("browser")) {
        fillBg(QColor(QStringLiteral("#2563eb")));
        p.setPen(QPen(Qt::white, 13));
        p.setBrush(Qt::NoBrush);
        p.drawEllipse(QPointF(128, 128), 74, 74);
        p.drawEllipse(QPointF(128, 128), 34, 74);
        p.drawLine(QPointF(54, 128), QPointF(202, 128));
    } else {
        fillBg(QColor(QStringLiteral("#8b5cf6")));
        p.setPen(Qt::NoPen);
        p.setBrush(Qt::white);
        p.drawEllipse(QPointF(96, 172), 26, 20);
        p.drawEllipse(QPointF(174, 152), 26, 20);
        p.drawRect(QRectF(112, 88, 12, 86));
        p.drawRect(QRectF(190, 68, 12, 86));
        QPainterPath beam;
        beam.moveTo(112, 88);
        beam.lineTo(202, 66);
        beam.lineTo(202, 96);
        beam.lineTo(112, 118);
        beam.closeSubpath();
        p.drawPath(beam);
    }
    p.end();
    if (!img.save(path, "PNG")) return {};
    return path;
}

QString OsuWaveEngine::resolveRpcCoverUrl(bool &pending) {
    pending = false;
    QString src;
    if (m_activeIsOsuWave) {
        // Use osu!wave's actual local artwork. Never fall back to the
        // assets.ppy.sh beatmap cover: it is a wide banner (1800x500) that
        // Discord crops into a heavily zoomed square and it does not match
        // the artwork shown inside osu!wave. If the local cover is still
        // uploading, refreshDiscordRpc() keeps the previous card instead of
        // publishing the wrong image.
        if (!m_artUrl.isEmpty()) src = m_artUrl;
        else src = m_metaArtUrl;
    } else {
        if (isHttpUrl(m_metaArtUrl)) src = m_metaArtUrl;
        else src = m_artUrl;
    }
    bool p = false;
    QString url = resolveRpcImageSource(src, p);
    pending = pending || p;
    if (url.isEmpty() && !pending) {
        const QString dir = QDir::homePath() + QStringLiteral("/.cache/kotsy-wi");
        QDir().mkpath(dir);
        const QString fallbackPath = dir + QStringLiteral("/discord-rpc-fallback.png");
        if (!QFileInfo::exists(fallbackPath)) {
            QImage fallback(512, 512, QImage::Format_ARGB32_Premultiplied);
            QPainter painter(&fallback);
            QLinearGradient gradient(0, 0, 512, 512);
            gradient.setColorAt(0.0, QColor(QStringLiteral("#172554")));
            gradient.setColorAt(1.0, QColor(QStringLiteral("#7c3aed")));
            painter.fillRect(fallback.rect(), gradient);
            painter.setPen(QPen(QColor(255, 255, 255, 45), 3));
            painter.setBrush(QColor(255, 255, 255, 16));
            painter.drawEllipse(QRect(56, 56, 400, 400));
            painter.setPen(Qt::white);
            QFont font = painter.font();
            font.setBold(true);
            font.setPixelSize(118);
            painter.setFont(font);
            painter.drawText(fallback.rect(), Qt::AlignCenter, QStringLiteral("k!"));
            font.setPixelSize(32);
            painter.setFont(font);
            painter.drawText(QRect(0, 350, 512, 70), Qt::AlignHCenter | Qt::AlignVCenter, QStringLiteral("KOTSY!WI"));
            painter.end();
            fallback.save(fallbackPath, "PNG");
        }
        url = resolveRpcImageSource(QUrl::fromLocalFile(fallbackPath).toString(), p);
        pending = pending || p;
    }
    return url;
}

void OsuWaveEngine::clearDiscordRpcPresence() {
    if (m_lastPresenceQueued || !m_lastPresenceJson.isEmpty()) {
        char *err = nullptr;
        kotsy_discord_presence_clear(&err);
        freeRustString(err);
    }
    m_lastPresenceJson.clear();
    m_rpcPresenceContentKey.clear();
    m_lastPresenceQueued = false;
    m_rpcStartSec = 0;
    m_rpcTrackKey.clear();
    m_rpcTsPlaying = false;
    m_rpcSeekDirty = false;
}

void OsuWaveEngine::refreshDiscordRpc() {
    const bool mediaActive = !m_playerBus.isEmpty() && !m_title.trimmed().isEmpty() &&
                             (m_status == QLatin1String("Playing") || m_status == QLatin1String("Paused"));

    // Keep the local preview icon in sync with the active source even while
    // Rich Presence is turned off in settings.
    if (mediaActive) {
        const QString src = m_activePlayerSource.isEmpty() ? QStringLiteral("other") : m_activePlayerSource;
        if (src != m_rpcSourceIconSource) {
            const QString iconPath = ensureRpcSourceIcon(src);
            m_rpcSourceIconSource = src;
            const QString iconUrl = iconPath.isEmpty() ? QString() : QUrl::fromLocalFile(iconPath).toString();
            if (m_rpcSourceIconUrl != iconUrl) {
                m_rpcSourceIconUrl = iconUrl;
                emit discordRpcChanged();
            }
        }
    } else if (!m_rpcSourceIconUrl.isEmpty()) {
        m_rpcSourceIconSource.clear();
        m_rpcSourceIconUrl.clear();
        emit discordRpcChanged();
    }

    if (!m_discordRpcEnabled) {
        if (m_lastPresenceQueued || !m_lastPresenceJson.isEmpty()) clearDiscordRpcPresence();
        return;
    }
    // The widget's presence always wins over other applications' Rich
    // Presence (osu!, browsers, desktop players): it is never suppressed by a
    // running client and the Rust worker re-asserts it periodically.
    if (!mediaActive) {
        clearDiscordRpcPresence();
        return;
    }

    const QString playerName = m_activeIsOsuWave
        ? QStringLiteral("osu!wave")
        : (m_activePlayerName.isEmpty() ? m_activePlayerSource : m_activePlayerName).trimmed();

    bool imagePending = false;
    const QString coverUrl = resolveRpcCoverUrl(imagePending);

    bool iconPending = false;
    QString iconUrl;
    const QString iconPath = ensureRpcSourceIcon(m_activePlayerSource);
    if (!iconPath.isEmpty()) {
        bool p = false;
        iconUrl = resolveRpcImageSource(QUrl::fromLocalFile(iconPath).toString(), p);
        iconPending = p;
    }

    const QString contentKey = m_title + QLatin1Char('|') + m_artist + QLatin1Char('|') +
                               playerName + QLatin1Char('|') + m_activePlayerSource;
    const bool sameContent = contentKey == m_rpcPresenceContentKey;

    QJsonObject previous;
    QString previousLarge;
    QString previousSmall;
    if (!m_lastPresenceJson.isEmpty()) {
        previous = QJsonDocument::fromJson(m_lastPresenceJson.toUtf8()).object();
        const QJsonObject prevAssets = previous.value(QStringLiteral("assets")).toObject();
        previousLarge = prevAssets.value(QStringLiteral("large_image")).toString();
        previousSmall = prevAssets.value(QStringLiteral("small_image")).toString();
    }

    QString largeImage = coverUrl;
    // Do not publish an incomplete card while the new cover is uploading.
    // Keep the previous card on screen until the new artwork is ready.
    if (largeImage.isEmpty()) {
        if (!previousLarge.isEmpty() && sameContent) {
            largeImage = previousLarge;
        } else {
            QTimer::singleShot(imagePending ? 450 : 1500, this, [this]() { refreshDiscordRpc(); });
            return;
        }
    }
    if (imagePending) {
        QTimer::singleShot(450, this, [this]() { refreshDiscordRpc(); });
    }

    QString smallImage = iconUrl;
    if (smallImage.isEmpty() && iconPending) {
        if (sameContent && !previousSmall.isEmpty()) smallImage = previousSmall;
        // The cover is already usable; the source icon is attached as soon as
        // its upload finishes.
        QTimer::singleShot(450, this, [this]() { refreshDiscordRpc(); });
    }

    QJsonObject act;
    act.insert(QStringLiteral("type"), 2);
    act.insert(QStringLiteral("name"), playerName.isEmpty() ? QStringLiteral("kotsy!wi") : truncatePresenceText(playerName, 64));
    act.insert(QStringLiteral("status_display_type"), 0);

    const QStringList order = parseRpcOrder(m_discordRpcOrderJson);
    QHash<QString, QString> fields;
    fields.insert(QStringLiteral("title"), m_title.trimmed());
    fields.insert(QStringLiteral("artist"), m_artist.trimmed());
    fields.insert(QStringLiteral("player"), QString());
    fields.insert(QStringLiteral("map"), m_rpcBookMapLabel.trimmed().isEmpty()
                                            ? QString()
                                            : (QStringLiteral("[") + m_rpcBookMapLabel.trimmed() + QStringLiteral("]")));
    QStringList lines;
    for (const QString &id : order) {
        const QString val = fields.value(id).trimmed();
        if (!val.isEmpty()) lines << truncatePresenceText(val, 96);
        if (lines.size() >= 2) break;
    }
    if (lines.isEmpty()) { clearDiscordRpcPresence(); return; }
    act.insert(QStringLiteral("details"), lines.value(0));
    QString state = lines.value(1);
    const bool ru = (m_lang == QLatin1String("ru"));
    if (m_status == QLatin1String("Paused")) {
        const QString pause = ru ? QStringLiteral("Пауза") : QStringLiteral("Paused");
        state = state.isEmpty() ? pause : state + QStringLiteral(" · ") + pause;
    }
    if (state.isEmpty()) state = QStringLiteral("kotsy!wi");
    if (!state.isEmpty()) act.insert(QStringLiteral("state"), truncatePresenceText(state, 128));

    QJsonObject assets;
    if (!largeImage.isEmpty() && isHttpUrl(largeImage)) {
        assets.insert(QStringLiteral("large_image"), largeImage);
    }
    if (!smallImage.isEmpty() && isHttpUrl(smallImage)) {
        assets.insert(QStringLiteral("small_image"), smallImage);
        const QString label = playerName.isEmpty() ? m_activePlayerSource : playerName;
        if (!label.isEmpty()) assets.insert(QStringLiteral("small_text"), truncatePresenceText(label, 128));
    }
    if (!assets.isEmpty()) act.insert(QStringLiteral("assets"), assets);

    if (m_discordRpcShowLinks) {
        QJsonArray buttons;
        const QString listenUrl = isHttpUrl(m_trackUrl) ? m_trackUrl : QString();
        const QString beatmapUrl = isHttpUrl(m_rpcBookMapUrl) ? m_rpcBookMapUrl : QString();
        auto addButton = [&buttons, ru](const QString &url, bool beatmap) {
            if (url.isEmpty() || buttons.size() >= 2) return;
            for (const QJsonValue &bv : buttons) {
                if (bv.toObject().value(QStringLiteral("url")).toString() == url) return;
            }
            QJsonObject b;
            b.insert(QStringLiteral("label"), beatmap ? (ru ? QStringLiteral("Карта") : QStringLiteral("Beatmap"))
                                                       : (ru ? QStringLiteral("Слушать") : QStringLiteral("Listen")));
            b.insert(QStringLiteral("url"), url);
            buttons.append(b);
        };
        addButton(listenUrl, false);
        addButton(beatmapUrl, true);
        if (!buttons.isEmpty()) act.insert(QStringLiteral("buttons"), buttons);
    }

    if (m_discordRpcShowTimeline && m_status == QLatin1String("Playing") && m_lengthSec > 0.5) {
        const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
        const QString key = m_playerBus + QLatin1Char('|') + m_title + QLatin1Char('|') + m_artist + QLatin1Char('|') + m_activePlayerName;
        if (m_rpcStartSec <= 0 || !m_rpcTsPlaying || key != m_rpcTrackKey || m_rpcSeekDirty) {
            const double pos = qBound(0.0, m_positionSec, m_lengthSec);
            m_rpcStartSec = nowSec - qRound64(pos);
            m_rpcTrackKey = key;
            m_rpcTsPlaying = true;
            m_rpcSeekDirty = false;
            m_rpcLastSeekAdjustMs = QDateTime::currentMSecsSinceEpoch();
        }
        const qint64 endSec = m_rpcStartSec + qRound64(m_lengthSec);
        if (endSec > m_rpcStartSec + 1) {
            QJsonObject ts;
            ts.insert(QStringLiteral("start"), double(m_rpcStartSec));
            ts.insert(QStringLiteral("end"), double(endSec));
            act.insert(QStringLiteral("timestamps"), ts);
        }
    } else {
        m_rpcTsPlaying = false;
        m_rpcStartSec = 0;
        m_rpcTrackKey.clear();
        m_rpcSeekDirty = false;
    }

    const QString json = QString::fromUtf8(QJsonDocument(act).toJson(QJsonDocument::Compact));
    if (json == m_lastPresenceJson && m_lastPresenceQueued) return;
    char *err = nullptr;
    const int st = kotsy_discord_presence_set(json.toUtf8().constData(), &err);
    const QString errStr = err ? QString::fromUtf8(err) : QString();
    freeRustString(err);
    if (st == KOTSY_DISCORD_OK) {
        m_lastPresenceJson = json;
        m_rpcPresenceContentKey = contentKey;
        m_lastPresenceQueued = true;
    } else {
        m_discordRpcError = errStr;
    }
    pollDiscordRpcState();
}

void OsuWaveEngine::pollDiscordRpcState() {
    if (!m_discordRpcEnabled) {
        if (m_discordRpcState != QLatin1String("off")) { m_discordRpcState = QStringLiteral("off"); emit discordRpcChanged(); }
        return;
    }
    char *err = nullptr;
    const int st = kotsy_discord_presence_status(&err);
    const QString errStr = err ? QString::fromUtf8(err) : QString();
    freeRustString(err);
    QString ns;
    switch (st) {
    case KOTSY_PRESENCE_ACTIVE: ns = QStringLiteral("active"); break;
    case KOTSY_PRESENCE_CONNECTING: ns = QStringLiteral("connecting"); break;
    case KOTSY_PRESENCE_ERROR: ns = QStringLiteral("error"); break;
    default: ns = QStringLiteral("idle"); break;
    }
    if (m_discordRpcState != ns || m_discordRpcError != errStr) {
        m_discordRpcState = ns;
        m_discordRpcError = errStr;
        emit discordRpcChanged();
    }
}

void OsuWaveEngine::setDiscordRpcEnabled(bool v) {
    if (m_discordRpcEnabled == v) return;
    m_discordRpcEnabled = v;
    emit discordRpcChanged();
    if (!v) {
        char *err = nullptr;
        kotsy_discord_presence_clear(&err);
        freeRustString(err);
        m_lastPresenceJson.clear();
        m_lastPresenceQueued = false;
        m_rpcStartSec = 0;
        m_rpcTrackKey.clear();
        m_rpcTsPlaying = false;
        m_rpcSeekDirty = false;
    }
    refreshDiscordRpc();
    pollDiscordRpcState();
}

void OsuWaveEngine::setDiscordRpcOrderJson(const QString &v) {
    if (m_discordRpcOrderJson == v) return;
    m_discordRpcOrderJson = v;
    emit discordRpcChanged();
    refreshDiscordRpc();
}

void OsuWaveEngine::setDiscordRpcShowLinks(bool v) {
    if (m_discordRpcShowLinks == v) return;
    m_discordRpcShowLinks = v;
    emit discordRpcChanged();
    refreshDiscordRpc();
}

void OsuWaveEngine::setDiscordRpcShowTimeline(bool v) {
    if (m_discordRpcShowTimeline == v) return;
    m_discordRpcShowTimeline = v;
    emit discordRpcChanged();
    refreshDiscordRpc();
}

void OsuWaveEngine::setMiniStickerUrl(const QString &v) {
    const QString s = v.trimmed();
    if (m_miniStickerUrl == s) return;
    m_miniStickerUrl = s;
    emit discordRpcChanged();
    refreshDiscordRpc();
}

QString OsuWaveEngine::loadConfigJson() {
    const QString dirPath = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + QStringLiteral("/kotsy-wi");
    QDir().mkpath(dirPath);
    QFile f(dirPath + QStringLiteral("/config.json"));
    if (f.open(QIODevice::ReadOnly)) {
        QJsonParseError error;
        QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &error);
        if (error.error == QJsonParseError::NoError && doc.isObject()) {
            QJsonObject obj = doc.object();
            // The light window theme was removed. Drop the legacy key while
            // loading so it cannot affect the UI or return to disk on save.
            obj.remove(QStringLiteral("lightGlobalTheme"));
            return QString::fromUtf8(QJsonDocument(obj).toJson(QJsonDocument::Compact));
        }
    }
    // Первый запуск: используем дефолты из QML, без миграции старых QSettings
    return QStringLiteral("{}");
}

void OsuWaveEngine::saveConfigJson(const QString &json) {
    const QString dirPath = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + QStringLiteral("/kotsy-wi");
    QDir().mkpath(dirPath);
    QJsonParseError error;
    QJsonDocument doc = QJsonDocument::fromJson(json.toUtf8(), &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject()) return;
    QJsonObject obj = doc.object();
    obj.remove(QStringLiteral("lightGlobalTheme"));
    QFile f(dirPath + QStringLiteral("/config.json"));
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
    }
}
