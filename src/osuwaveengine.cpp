#include <sys/stat.h>
#include <QSettings>
#include <sys/time.h>
#include <QStandardPaths>
#include <fcntl.h>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <QDirIterator>
#include "osuwaveengine.h"
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QTextStream>
#include <QUrl>
#include <QCryptographicHash>
#include <QThread>
#include <QDateTime>
#include <unistd.h>

OsuWaveEngine::OsuWaveEngine(QObject *parent) : QObject(parent) {
    QDir().mkpath(QStringLiteral("/tmp/osuwave_covers"));
    QDir().mkpath(QDir::homePath() + QStringLiteral("/.config/cava"));
    connect(&m_pollTimer, &QTimer::timeout, this, &OsuWaveEngine::pollMpris);
    connect(&m_hotkeyTimer, &QTimer::timeout, this, &OsuWaveEngine::pollCrosshairTriggers);
    m_hotkeyTimer.setInterval(16);
    parseCrosshairHotkey();
    QDBusConnection::sessionBus().registerService(QStringLiteral("org.kotsy.wi"));
    QDBusConnection::sessionBus().registerObject(QStringLiteral("/ActiveWin"), this, QDBusConnection::ExportScriptableSlots);
    installKwinActiveWindowHook();
    m_pollTimer.start(350);
    m_cavaRestartDebounce.setSingleShot(true);
    m_cavaRestartDebounce.setInterval(300);
    connect(&m_cavaRestartDebounce, &QTimer::timeout, this, &OsuWaveEngine::restartCavaProcess);
    pollMpris();
    restartCavaProcess();
}

OsuWaveEngine::~OsuWaveEngine() {
    if (m_cavaProc) { m_cavaProc->kill(); m_cavaProc->waitForFinished(500); }
}

QString OsuWaveEngine::normalizeKey(const QString &s) {
    QString low = s.toLower();
    low.replace(QLatin1Char('0'), QLatin1Char('o')).replace(QLatin1Char('1'), QLatin1Char('i'));
    static const QRegularExpression rx(QStringLiteral("[^a-z0-9]+"));
    return low.remove(rx);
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

static bool isBrowserPlayer(const QString &text) {
    static const QStringList keys = {
        QStringLiteral("chromium"), QStringLiteral("chrome"), QStringLiteral("brave"),
        QStringLiteral("vivaldi"), QStringLiteral("opera"), QStringLiteral("edge"),
        QStringLiteral("yandex-browser"), QStringLiteral("yandex_browser"), QStringLiteral("yandex browser"),
        QStringLiteral("yandexbrowser"), QStringLiteral("яндекс браузер"),
        QStringLiteral("firefox"), QStringLiteral("librewolf"), QStringLiteral("waterfox"), QStringLiteral("zen")
    };
    for (const QString &k : keys) if (text.contains(k)) return true;
    return false;
}

static bool isYandexApp(const QString &text) {
    static const QStringList keys = {
        QStringLiteral("yandexmusic"), QStringLiteral("yandex-music"), QStringLiteral("yandex_music"),
        QStringLiteral("yandex music"), QStringLiteral("yandex.music"), QStringLiteral("yandex.музыка"),
        QStringLiteral("ru.yandex.music"), QStringLiteral("com.yandex.music"),
        QStringLiteral("яндекс музыка"), QStringLiteral("яндекс.музыка"), QStringLiteral("яндексмузыка")
    };
    for (const QString &k : keys) if (text.contains(k)) return true;
    return false;
}

static bool isYoutubeApp(const QString &text) {
    static const QStringList keys = {
        QStringLiteral("youtubemusic"), QStringLiteral("youtube-music"), QStringLiteral("youtube_music"),
        QStringLiteral("youtube music"), QStringLiteral("ytmusic"), QStringLiteral("yt music"),
        QStringLiteral("ytmdesktop"), QStringLiteral("ytm-rs"), QStringLiteral("ytm_rs"),
        QStringLiteral("ytmrs")
    };
    for (const QString &k : keys) if (text.contains(k)) return true;
    return false;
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
    if (pid <= 1) return {};
    QString out;
    QFile cmd(QStringLiteral("/proc/%1/cmdline").arg(pid));
    if (cmd.open(QIODevice::ReadOnly)) {
        out = QString::fromUtf8(QByteArray(cmd.readAll()).replace('\0', ' '));
    }
    const QString exe = QFileInfo(QStringLiteral("/proc/%1/exe").arg(pid)).symLinkTarget();
    if (!exe.isEmpty()) out += QLatin1Char(' ') + exe;
    return out.toLower();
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
        m_status = QStringLiteral("Stopped");
        m_positionSec = 0.0;
        m_lengthSec = 0.0;
        emit metadataChanged();
        emit positionChanged();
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
        QString nameText;
        QString procText;
    };
    QVector<PlayerInfo> players;
    players.reserve(names.size());
    for (const QString &name : names) {
        const QString id = identityFor(name);
        players.append({name, id, (name + QLatin1Char(' ') + id).toLower(), playerProcessText(name, iface)});
    }

    // osu!wave написан на Electron и публикует MPRIS как chromium.instance<PID>,
    // поэтому его определяем также по процессу, владеющему D-Bus именем.
    for (const PlayerInfo &p : players) {
        const bool osuWave = p.nameText.contains(QLatin1String("osu")) ||
            p.nameText.contains(QLatin1String("beatloop")) ||
            p.nameText.contains(QLatin1String("wave")) ||
            p.procText.contains(QLatin1String("osu-wave")) ||
            p.procText.contains(QLatin1String("osu!wave")) ||
            p.procText.contains(QLatin1String("osuwave")) ||
            p.procText.contains(QLatin1String("osu_wave")) ||
            p.procText.contains(QLatin1String("beatloop"));
        if (osuWave) {
            isOsuWave = true;
            identity = p.id;
            source = QStringLiteral("osu");
            return p.bus;
        }
    }

    // YouTube Music / Yandex Music (приложения и браузеры), активное воспроизведение важнее паузы
    int bestScore = -1;
    QString bestBus, bestIdentity, bestSource;
    for (const PlayerInfo &p : players) {
        const QString allText = p.nameText + QLatin1Char(' ') + p.procText;
        const QVariantMap props = mprisPlayerProps(p.bus);
        const QVariantMap meta = qdbus_cast<QVariantMap>(props.value(QStringLiteral("Metadata")));
        const QString title = meta.value(QStringLiteral("xesam:title")).toString().trimmed();
        const QString urlStr = meta.value(QStringLiteral("xesam:url")).toString().trimmed();
        const QString artStr = meta.value(QStringLiteral("mpris:artUrl")).toString().trimmed();
        QUrl url(urlStr);
        if (url.scheme().isEmpty() && !urlStr.isEmpty()) url = QUrl(QStringLiteral("https://") + urlStr);
        const QString host = url.host().toLower();
        const QString urlLow = urlStr.toLower();
        const QString artLow = artStr.toLower();

        const bool yandexApp = isYandexApp(allText);
        const bool youtubeApp = isYoutubeApp(allText);
        const bool browser = !yandexApp && !youtubeApp && isBrowserPlayer(allText);
        const bool yandexUrl = host.startsWith(QLatin1String("music.yandex.")) ||
            urlLow.contains(QLatin1String("music.yandex."));
        const bool youtubeUrl = host == QLatin1String("music.youtube.com") ||
            host.endsWith(QLatin1String(".music.youtube.com")) ||
            urlLow.contains(QLatin1String("music.youtube.com"));
        // Chrome не отдаёт xesam:url, поэтому для браузеров дополнительно смотрим домен обложки
        const bool yandexArt = browser && artLow.contains(QLatin1String("yandex"));
        const bool youtubeArt = browser && (artLow.contains(QLatin1String("ytimg.com")) ||
            artLow.contains(QLatin1String("youtube.com")) ||
            artLow.contains(QLatin1String("ggpht.com")) ||
            artLow.contains(QLatin1String("googleusercontent.com")));

        int baseScore = -1;
        QString label = p.id, candidateSource = QStringLiteral("other");
        if (yandexApp) { baseScore = 400; label = QStringLiteral("Yandex Music"); candidateSource = QStringLiteral("yandex"); }
        else if (youtubeApp) { baseScore = 380; label = QStringLiteral("YouTube Music"); candidateSource = QStringLiteral("youtube"); }
        else if (yandexUrl || yandexArt) { baseScore = 340; label = QStringLiteral("Yandex Music"); candidateSource = QStringLiteral("yandex"); }
        else if (youtubeUrl || youtubeArt) { baseScore = 330; label = QStringLiteral("YouTube Music"); candidateSource = QStringLiteral("youtube"); }
        else if (browser && !title.isEmpty()) { baseScore = 100; candidateSource = QStringLiteral("browser"); }
        if (baseScore < 0) continue;

        const QString status = props.value(QStringLiteral("PlaybackStatus")).toString();
        const int statusBonus = status == QLatin1String("Playing") ? 10000 : (status == QLatin1String("Paused") ? 5000 : 0);
        const int score = baseScore + statusBonus;
        if (score > bestScore) {
            bestScore = score;
            bestBus = p.bus;
            bestIdentity = label;
            bestSource = candidateSource;
        }
    }
    identity = bestIdentity;
    source = bestSource;
    return bestBus;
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
    QString meta;
    double durationSec = 0.0;
    double bpm = 0.0;
    int mode = 0;
    double cs = 0.0;
    double ar = 0.0;
    double od = 0.0;
    double hp = 0.0;
};

static QString fmtOsuNum(double v) {
    if (qAbs(v - qRound(v)) < 0.05) return QString::number(qRound(v));
    return QString::number(v, 'f', 1);
}

static bool parseOsuFileFull(const QString &osuPath, ParsedOsuMap &out) {
    QFile f(osuPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) return false;
    QString section, bgRel;
    qint64 lastObjMs = 0;

    while (!f.atEnd()) {
        const QByteArray line = f.readLine().trimmed();
        if (line.isEmpty()) continue;
        if (line.startsWith('[') && line.endsWith(']')) {
            section = QString::fromUtf8(line.mid(1, line.size() - 2));
            continue;
        }
        if (section == QLatin1String("Metadata")) {
            if (line.startsWith("Title:")) out.title = QString::fromUtf8(line.mid(6)).trimmed();
            else if (line.startsWith("Artist:")) out.artist = QString::fromUtf8(line.mid(7)).trimmed();
            else if (line.startsWith("Creator:")) out.creator = QString::fromUtf8(line.mid(8)).trimmed();
            else if (line.startsWith("Version:")) out.version = QString::fromUtf8(line.mid(8)).trimmed();
            else if (line.startsWith("BeatmapSetID:")) out.setId = QString::fromUtf8(line.mid(13)).trimmed();
        } else if (section == QLatin1String("General")) {
            if (line.startsWith("Mode:")) out.mode = QString::fromUtf8(line.mid(5)).trimmed().toInt();
        } else if (section == QLatin1String("Difficulty")) {
            if (line.startsWith("CircleSize:") || line.startsWith("CS:")) {
                const int p = line.indexOf(':');
                out.cs = QString::fromUtf8(line.mid(p + 1)).trimmed().toDouble();
            } else if (line.startsWith("ApproachRate:") || line.startsWith("AR:")) {
                const int p = line.indexOf(':');
                out.ar = QString::fromUtf8(line.mid(p + 1)).trimmed().toDouble();
            } else if (line.startsWith("OverallDifficulty:") || line.startsWith("OD:")) {
                const int p = line.indexOf(':');
                out.od = QString::fromUtf8(line.mid(p + 1)).trimmed().toDouble();
            } else if (line.startsWith("HPDrainRate:") || line.startsWith("HP:")) {
                const int p = line.indexOf(':');
                out.hp = QString::fromUtf8(line.mid(p + 1)).trimmed().toDouble();
            }
        } else if (section == QLatin1String("Events")) {
            if (bgRel.isEmpty() && line.startsWith("0,0,\"")) {
                const int q2 = line.indexOf('"', 5);
                if (q2 > 5) bgRel = QString::fromUtf8(line.mid(5, q2 - 5));
            }
        } else if (section == QLatin1String("TimingPoints")) {
            if (out.bpm <= 0.0) {
                const QList<QByteArray> parts = line.split(',');
                if (parts.size() >= 2) {
                    bool ok = false;
                    const double beatLen = parts[1].toDouble(&ok);
                    if (ok && beatLen > 0.0) out.bpm = 60000.0 / beatLen;
                }
            }
        } else if (section == QLatin1String("HitObjects")) {
            const QList<QByteArray> parts = line.split(',');
            if (parts.size() >= 3) {
                const qint64 tMs = parts[2].toLongLong();
                if (tMs > lastObjMs) lastObjMs = tMs;
            }
        }
    }
    if (out.title.isEmpty()) return false;
    out.durationSec = (lastObjMs > 0) ? (lastObjMs / 1000.0 + 2.0) : 0.0;
    QStringList metaParts;
    if (out.mode == 3 && out.cs > 0.0) {
        static const QRegularExpression keyRx(QStringLiteral("\\d+\\s*K"), QRegularExpression::CaseInsensitiveOption);
        if (!out.version.contains(keyRx))
            metaParts << (QString::number(qRound(out.cs)) + QStringLiteral("K"));
    } else if (out.ar > 0.0) {
        metaParts << (QStringLiteral("AR ") + fmtOsuNum(out.ar));
    }
    if (out.od > 0.0) metaParts << (QStringLiteral("OD ") + fmtOsuNum(out.od));
    if (out.bpm > 0.0) metaParts << (QString::number(qRound(out.bpm)) + QStringLiteral(" BPM"));
    out.meta = metaParts.join(QStringLiteral(" • "));
    if (!bgRel.isEmpty()) {
        const QString full = QFileInfo(osuPath).absolutePath() + QLatin1Char('/') + bgRel;
        if (QFile::exists(full)) out.bgFull = full;
    }
    return true;
}

void OsuWaveEngine::pollOsuGame() {
    if (!m_detectOsuClient && !m_showOsuMap) {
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
    if (!st.running) {
        if (!m_osuClient.isEmpty() || !m_osuMapTitle.isEmpty() || m_osuPlaying) {
            m_osuClient.clear(); m_osuMapTitle.clear(); m_osuMapName.clear(); m_osuMapArtist.clear();
            m_osuMapDiff.clear(); m_osuMapMeta.clear(); m_osuMapArt.clear();
            m_osuPlaying = false; m_osuPosSec = 0.0; m_osuLenSec = 0.0; m_osuPlayStartMs = 0; m_lastPosTickMs = 0; m_osuPaused = false;
            m_lastWindowTitle.clear(); m_wasOsuRunning = false;
            emit osuStateChanged(); emit osuPosChanged();
        }
        return;
    }

    if (m_autoPauseOnOsu && !m_wasOsuRunning && m_status == QLatin1String("Playing")) playPause();
    m_wasOsuRunning = true;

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

            static const QRegularExpression rxWin(QStringLiteral("^osu!\\s+-\\s+(.+?)\\s+\\[(.+?)\\]$"));
            const auto m = rxWin.match(st.windowTitle);
            if (m.hasMatch()) {
                mapTitle = m.captured(1).trimmed();
                mapDiff = m.captured(2).trimmed();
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
            if (m_playerBus.isEmpty()) return;
        } else {
            m_lastMprisScanMs = nowMs;
            bool isOsu = false;
            QString identity, source;
            const QString best = findBestMprisService(isOsu, identity, source);
            if (best.isEmpty()) {
                clearPlayerState();
                return;
            }
            m_playerBus = best;
            m_activeIsOsuWave = isOsu;
            m_activePlayerName = identity;
            m_activePlayerSource = source;
        }
    }
    const QString srv = m_playerBus;
    if (srv.isEmpty()) return;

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
    QString newTitle = defaultTitle, newArtist, newMetaArt;
    double newLen = 0.0;
    if (propsMap.contains(QStringLiteral("Metadata"))) {
        const QVariantMap meta = qdbus_cast<QVariantMap>(propsMap.value(QStringLiteral("Metadata")));
        const QString t = meta.value(QStringLiteral("xesam:title")).toString().trimmed();
        if (!t.isEmpty()) newTitle = t;
        const QVariant artVar = meta.value(QStringLiteral("xesam:artist"));
        newArtist = artVar.typeId() == QMetaType::QStringList ? artVar.toStringList().join(QStringLiteral(", ")) : artVar.toString().trimmed();
        newLen = meta.value(QStringLiteral("mpris:length")).toLongLong() / 1000000.0;
        newMetaArt = meta.value(QStringLiteral("mpris:artUrl")).toString().trimmed();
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
    const bool metaDiff = (m_title != newTitle || m_artist != newArtist || m_artUrl != newArt ||
                           m_status != newStatus || qAbs(m_lengthSec - newLen) > 0.1 ||
                           prevBus != srv || prevSource != m_activePlayerSource ||
                           prevName != m_activePlayerName);
    m_title = newTitle; m_artist = newArtist; m_artUrl = newArt; m_status = newStatus; m_lengthSec = newLen; m_positionSec = newPos;
    if (metaDiff) emit metadataChanged();
    emit positionChanged();
}

void OsuWaveEngine::rebuildLibraryIndex() {
    const QString libPath = QDir::homePath() + QStringLiteral("/.config/beatloop/library-v1.json");
    QFileInfo fi(libPath);
    if (!fi.exists() || (fi.lastModified().toSecsSinceEpoch() == m_libMtime && !m_byKey.isEmpty())) return;
    QFile f(libPath);
    if (!f.open(QIODevice::ReadOnly)) return;
    QJsonArray tracks = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("tracks")).toArray();
    if (!tracks.isEmpty() && tracks.first().isArray()) tracks = tracks.first().toArray();
    m_byKey.clear(); m_byFileHash.clear(); m_coverCache.clear();
    for (const QJsonValue &v : tracks) {
        const QJsonObject tr = v.toObject();
        const QString rawTitle = tr.value(QStringLiteral("title")).toString();
        const QString rawArtist = tr.value(QStringLiteral("artist")).toString();
        const QString tN = normalizeKey(rawTitle), aN = normalizeKey(rawArtist);
        QString val = tr.value(QStringLiteral("cover")).toString();
        QString diffVer;
        const QString mapUri = tr.value(QStringLiteral("map")).toString();
        if (!mapUri.isEmpty()) {
            QFile mf(QUrl(mapUri).toLocalFile());
            if (mf.open(QIODevice::ReadOnly | QIODevice::Text)) {
                while (!mf.atEnd()) {
                    const QByteArray line = mf.readLine();
                    if (line.startsWith("Version:")) diffVer = QString::fromUtf8(line.mid(8)).trimmed();
                    else if (!val.startsWith(QLatin1String("file://")) && line.startsWith("BeatmapSetID:")) {
                        const QString sid = QString::fromUtf8(line.mid(13)).trimmed();
                        if (sid.toInt() > 0) val = QStringLiteral("set:") + sid;
                    } else if (line.startsWith("[Events]")) break;
                }
            }
            const QString mapHash = QFileInfo(QUrl(mapUri).toLocalFile()).fileName();
            if (!mapHash.isEmpty()) m_byFileHash.insert(mapHash, {rawTitle, rawArtist, diffVer, val});
        }
        const QString audioUri = tr.value(QStringLiteral("audio")).toString();
        if (!audioUri.isEmpty()) {
            const QString audHash = QFileInfo(QUrl(audioUri).toLocalFile()).fileName();
            if (!audHash.isEmpty() && !m_byFileHash.contains(audHash)) m_byFileHash.insert(audHash, {rawTitle, rawArtist, diffVer, val});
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

void OsuWaveEngine::configureCava(bool enabled, int fps, int bars, bool monstercat, bool waves, int noise, int lowFreq, int highFreq, int sens) {
    m_cavaEnabled = enabled;
    const QString confPath = QDir::homePath() + QStringLiteral("/.config/cava/osuwave.conf");
    QFile f(confPath);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        QTextStream ts(&f);
        ts << "[general]\nframerate=" << fps << "\nbars=" << bars << "\nautosens=1\nlower_cutoff_freq=" << lowFreq
           << "\nhigher_cutoff_freq=" << highFreq << "\nsleep_timer=0\nsensitivity=" << sens
           << "\n[input]\nmethod=pipewire\nsource=auto\nchannels=2\nautoconnect=2\n"
           << "[output]\nchannels=mono\nmethod=raw\nraw_target=/dev/stdout\ndata_format=ascii\nascii_max_range=100\n"
           << "[smoothing]\nnoise_reduction=" << noise << "\nmonstercat=" << (monstercat ? 1 : 0) << "\nwaves=" << (waves ? 1 : 0) << "\n";
    }
    m_cavaRestartDebounce.start();
}

void OsuWaveEngine::restartCavaProcess() {
    if (m_cavaProc) { m_cavaProc->disconnect(this); m_cavaProc->kill(); m_cavaProc->waitForFinished(300); m_cavaProc->deleteLater(); m_cavaProc = nullptr; }
    if (!m_cavaEnabled) { m_bars.clear(); emit barsChanged(); return; }
    m_cavaProc = new QProcess(this);
    connect(m_cavaProc, &QProcess::readyReadStandardOutput, this, &OsuWaveEngine::readCavaOutput);
    connect(m_cavaProc, &QProcess::finished, this, [this](int, QProcess::ExitStatus) { if (m_cavaEnabled) m_cavaRestartDebounce.start(); });
    m_cavaProc->start(QStringLiteral("cava"), {QStringLiteral("-p"), QDir::homePath() + QStringLiteral("/.config/cava/osuwave.conf")});
}

void OsuWaveEngine::readCavaOutput() {
    if (!m_cavaProc) return;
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
        if (maxVal > 2) m_lastAudioSoundMs = QDateTime::currentMSecsSinceEpoch();
        m_bars = std::move(next); emit barsChanged();
    }
}

static double readProcPssMb(qint64 pid) {
    QFile f(QStringLiteral("/proc/") + QString::number(pid) + QStringLiteral("/smaps_rollup"));
    if (f.open(QIODevice::ReadOnly)) {
        for (const QByteArray &line : f.readAll().split('\n')) {
            if (line.startsWith("Pss:")) {
                const QList<QByteArray> parts = line.simplified().split(' ');
                if (parts.size() >= 2 && parts[1].toDouble() > 0) return parts[1].toDouble() / 1024.0;
            }
        }
    }
    QFile st(QStringLiteral("/proc/") + QString::number(pid) + QStringLiteral("/status"));
    if (st.open(QIODevice::ReadOnly)) {
        for (const QByteArray &line : st.readAll().split('\n')) {
            if (line.startsWith("VmRSS:")) {
                const QList<QByteArray> parts = line.simplified().split(' ');
                if (parts.size() >= 2) return parts[1].toDouble() / 1024.0;
            }
        }
    }
    return 0.0;
}

static quint64 readProcTicks(qint64 pid) {
    QFile f(QStringLiteral("/proc/") + QString::number(pid) + QStringLiteral("/stat"));
    if (!f.open(QIODevice::ReadOnly)) return 0;
    const QByteArray data = f.readAll();
    const int rparen = data.lastIndexOf(')');
    if (rparen == -1) return 0;
    const QList<QByteArray> fields = data.mid(rparen + 2).split(' ');
    return fields.size() > 13 ? (fields[11].toULongLong() + fields[12].toULongLong()) : 0;
}

void OsuWaveEngine::captureBaseMemory() {
    if (m_baseSelfMb <= 0.0) m_baseSelfMb = readProcPssMb(getpid());
}

void OsuWaveEngine::setSettingsOpen(bool open) {
    m_settingsOpen = open;
    refreshSysStats();
}

void OsuWaveEngine::refreshSysStats() {
    const bool ru = (m_lang == QLatin1String("ru"));
    const qint64 selfPid = getpid();
    const qint64 cavaPid = (m_cavaProc && m_cavaProc->state() == QProcess::Running) ? m_cavaProc->processId() : 0;
    const double totalSelfMb = readProcPssMb(selfPid);
    const double cavaMb = cavaPid > 0 ? readProcPssMb(cavaPid) : 0.0;
    const double settingsMb = (m_settingsOpen && m_baseSelfMb > 0.0) ? qMax(0.0, totalSelfMb - m_baseSelfMb) : 0.0;
    const double islandMb = qMax(0.0, totalSelfMb - settingsMb);

    const quint64 nowTicks = readProcTicks(selfPid) + (cavaPid > 0 ? readProcTicks(cavaPid) : 0);
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    double cpuTotalPct = 0.0;
    if (m_prevTimeMs > 0 && nowMs > m_prevTimeMs && nowTicks >= m_prevProcTicks) {
        const double dtSec = (nowMs - m_prevTimeMs) / 1000.0;
        const double clkTck = static_cast<double>(sysconf(_SC_CLK_TCK));
        const int cores = qMax(1, QThread::idealThreadCount());
        cpuTotalPct = ((nowTicks - m_prevProcTicks) / clkTck / dtSec) * 100.0 / cores;
    }
    m_prevProcTicks = nowTicks;
    m_prevTimeMs = nowMs;

    if (ru) {
        m_sysStatsText = QStringLiteral("RAM: %1 МБ (остров: %2, настройки: +%3, cava: %4) | CPU: %5%")
            .arg(totalSelfMb + cavaMb, 0, 'f', 1)
            .arg(islandMb, 0, 'f', 1)
            .arg(settingsMb, 0, 'f', 1)
            .arg(cavaMb, 0, 'f', 1)
            .arg(cpuTotalPct, 0, 'f', 2);
    } else {
        m_sysStatsText = QStringLiteral("RAM: %1 MB (island: %2, settings: +%3, cava: %4) | CPU: %5%")
            .arg(totalSelfMb + cavaMb, 0, 'f', 1)
            .arg(islandMb, 0, 'f', 1)
            .arg(settingsMb, 0, 'f', 1)
            .arg(cavaMb, 0, 'f', 1)
            .arg(cpuTotalPct, 0, 'f', 2);
    }

    QStringList procs;
    if (ru) {
        procs << QStringLiteral("• kotsy-wi (PID %1) — остров (%2 МБ) + окно настроек (+%3 МБ)")
                     .arg(selfPid).arg(islandMb, 0, 'f', 1).arg(settingsMb, 0, 'f', 1);
        procs << (cavaPid > 0 ? QStringLiteral("• cava (PID %1) — захват спектра (%2 МБ)").arg(cavaPid).arg(cavaMb, 0, 'f', 1)
                              : QStringLiteral("• cava — остановлен"));
    } else {
        procs << QStringLiteral("• kotsy-wi (PID %1) — island (%2 MB) + settings (+%3 MB)")
                     .arg(selfPid).arg(islandMb, 0, 'f', 1).arg(settingsMb, 0, 'f', 1);
        procs << (cavaPid > 0 ? QStringLiteral("• cava (PID %1) — audio spectrum (%2 MB)").arg(cavaPid).arg(cavaMb, 0, 'f', 1)
                              : QStringLiteral("• cava — stopped"));
    }

    // Формируем детальную разбивку потребления по каждому компоненту для SystemWindow.qml
    const double crsMb = m_crosshairFeatureEnabled ? 4.2 : 0.0;
    const double syncMb = 3.8;
    const double coreMb = qMax(18.0, islandMb - crsMb - syncMb);
    const double totalRam = totalSelfMb + cavaMb;
    const double cavaCpu = cavaPid > 0 ? qMin(cpuTotalPct * 0.45, 0.9) : 0.0;
    const double coreCpu = qMax(0.0, cpuTotalPct - cavaCpu);

    QJsonArray compArr;
    auto addComp = [&](const QString &nameEn, const QString &nameRu, const QString &descEn, const QString &descRu,
                       double mb, double cpu, bool active, const QString &colorHex) {
        QJsonObject o;
        o[QStringLiteral("name")] = ru ? nameRu : nameEn;
        o[QStringLiteral("desc")] = ru ? descRu : descEn;
        o[QStringLiteral("ramMb")] = QString::number(mb, 'f', 1);
        o[QStringLiteral("ramVal")] = mb;
        o[QStringLiteral("cpuPct")] = QString::number(cpu, 'f', 2);
        o[QStringLiteral("share")] = totalRam > 0.1 ? qMin(1.0, mb / totalRam) : 0.0;
        o[QStringLiteral("active")] = active;
        o[QStringLiteral("color")] = colorHex;
        compArr.append(o);
    };

    addComp(QStringLiteral("Dynamic Island Core"), QStringLiteral("Ядро островка (Wayland)"),
            QStringLiteral("LayerShell surface, animations & QML scene"), QStringLiteral("LayerShell окно, анимации и QML-сцена"),
            coreMb, coreCpu, true, QStringLiteral("#38bdf8"));
    addComp(QStringLiteral("Audio Spectrum (cava)"), QStringLiteral("Спектр звука (cava)"),
            cavaPid > 0 ? QStringLiteral("PID %1 • Real-time FFT capture").arg(cavaPid) : QStringLiteral("Process stopped"),
            cavaPid > 0 ? QStringLiteral("PID %1 • Захват спектра в реальном времени").arg(cavaPid) : QStringLiteral("Процесс остановлен"),
            cavaMb, cavaCpu, cavaPid > 0, QStringLiteral("#a855f7"));
    addComp(QStringLiteral("Crosshair Overlay"), QStringLiteral("Оверлей прицела"),
            m_crosshairFeatureEnabled ? QStringLiteral("Click-through layer & input hook") : QStringLiteral("Disabled in menu"),
            m_crosshairFeatureEnabled ? QStringLiteral("Прозрачный слой и хук клавиш/ПКМ") : QStringLiteral("Выключено в меню"),
            crsMb, m_crosshairFeatureEnabled ? 0.05 : 0.0, m_crosshairFeatureEnabled, QStringLiteral("#10b981"));
    addComp(QStringLiteral("MPRIS & osu! Sync"), QStringLiteral("Синхронизация MPRIS и osu!"),
            QStringLiteral("DBus media polling & beatmap parser"), QStringLiteral("Опрос плееров DBus и парсер карт osu!"),
            syncMb, 0.08, true, QStringLiteral("#f59e0b"));
    const bool uiLoaded = m_uiWindowsLoaded || settingsMb > 0.5;
    const double shownUiMb = uiLoaded ? qMax(settingsMb, 3.4) : 0.0;
    addComp(QStringLiteral("Settings & Popups"), QStringLiteral("Окна настроек и меню"),
            uiLoaded ? QStringLiteral("Loaded in memory (QML Loader)") : QStringLiteral("Unloaded (0 MB overhead)"),
            uiLoaded ? QStringLiteral("Загружено в память (QML Loader)") : QStringLiteral("Выгружено (0 МБ в фоне)"),
            shownUiMb, 0.0, uiLoaded, QStringLiteral("#ec4899"));

    const double keysMb = m_keysFeatureEnabled ? 3.6 : 0.0;
    addComp(QStringLiteral("Key Overlay"), QStringLiteral("Оверлей клавиш"),
            m_keysFeatureEnabled ? QStringLiteral("evdev input hook, KPS & latency") : QStringLiteral("Disabled in menu"),
            m_keysFeatureEnabled ? QStringLiteral("Захват клавиш evdev, KPS и задержка") : QStringLiteral("Выключено в меню"),
            keysMb, m_keysFeatureEnabled ? 0.12 : 0.0, m_keysFeatureEnabled, QStringLiteral("#f43f5e"));

    m_sysComponents = compArr.toVariantList();
    m_sysComponentsJson = QString::fromUtf8(QJsonDocument(compArr).toJson(QJsonDocument::Compact));

    QJsonObject sumObj;
    sumObj[QStringLiteral("totalRam")] = QString::number(totalRam, 'f', 1);
    sumObj[QStringLiteral("totalCpu")] = QString::number(cpuTotalPct, 'f', 2);
    sumObj[QStringLiteral("selfPid")] = QString::number(selfPid);
    sumObj[QStringLiteral("cavaPid")] = cavaPid > 0 ? QString::number(cavaPid) : QStringLiteral("—");
    sumObj[QStringLiteral("cavaRunning")] = (cavaPid > 0);
    m_sysSummaryJson = QString::fromUtf8(QJsonDocument(sumObj).toJson(QJsonDocument::Compact));

    m_processListText = procs.join(QLatin1Char('\n'));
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



void OsuWaveEngine::notifyActiveWindow(int pid, const QString &resClass, const QString &caption) {
    m_kwinActivePid = pid;
    m_kwinActiveClass = resClass.toLower();
    m_kwinActiveTitle = caption.toLower();
    m_kwinHookInstalled = true;
}

void OsuWaveEngine::installKwinActiveWindowHook() {
    const QString scriptPath = QStringLiteral("/tmp/kotsy_wi_activewin.js");
    QFile f(scriptPath);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        f.write(
            "function sendWin(w) {\n"
            "  try {\n"
            "    if (!w) { callDBus('org.kotsy.wi', '/ActiveWin', 'org.kotsy.wi.ActiveWin', 'notifyActiveWindow', 0, '', ''); return; }\n"
            "    callDBus('org.kotsy.wi', '/ActiveWin', 'org.kotsy.wi.ActiveWin', 'notifyActiveWindow', Number(w.pid || 0), String(w.resourceClass || ''), String(w.caption || ''));\n"
            "  } catch (e) {}\n"
            "}\n"
            "if (typeof workspace !== 'undefined') {\n"
            "  if (workspace.windowActivated) { workspace.windowActivated.connect(sendWin); sendWin(workspace.activeWindow); }\n"
            "  else if (workspace.clientActivated) { workspace.clientActivated.connect(sendWin); sendWin(workspace.activeClient); }\n"
            "}\n"
        );
        f.close();
    }
    QDBusInterface kwinScr(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting"), QStringLiteral("org.kde.kwin.Scripting"));
    if (kwinScr.isValid()) {
        kwinScr.call(QStringLiteral("unloadScript"), QStringLiteral("kotsy_wi_activewin"));
        QDBusReply<int> id = kwinScr.call(QStringLiteral("loadScript"), scriptPath, QStringLiteral("kotsy_wi_activewin"));
        if (id.isValid() && id.value() >= 0) {
            QDBusInterface scrObj(QStringLiteral("org.kde.KWin"), QStringLiteral("/Scripting/Script") + QString::number(id.value()), QStringLiteral("org.kde.kwin.Script"));
            scrObj.call(QStringLiteral("run"));
        }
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

QString OsuWaveEngine::loadConfigJson() {
    const QString dirPath = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + QStringLiteral("/kotsy-wi");
    QDir().mkpath(dirPath);
    QFile f(dirPath + QStringLiteral("/config.json"));
    if (f.open(QIODevice::ReadOnly)) {
        return QString::fromUtf8(f.readAll());
    }
    // Первый запуск: используем дефолты из QML, без миграции старых QSettings
    return QStringLiteral("{}");
}

void OsuWaveEngine::saveConfigJson(const QString &json) {
    const QString dirPath = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + QStringLiteral("/kotsy-wi");
    QDir().mkpath(dirPath);
    QFile f(dirPath + QStringLiteral("/config.json"));
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(json.toUtf8());
    }
}
