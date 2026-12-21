#include <QDirIterator>
#include "osuwaveengine.h"
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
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

QString OsuWaveEngine::findOsuWaveService() const {
    auto iface = QDBusConnection::sessionBus().interface();
    if (!iface) return {};
    for (const QString &name : iface->registeredServiceNames().value()) {
        if (!name.startsWith(QLatin1String("org.mpris.MediaPlayer2."))) continue;
        const QString low = name.toLower();
        if (low.contains(QLatin1String("osu")) || low.contains(QLatin1String("wave")) ||
            low.contains(QLatin1String("beatloop")) || low.contains(QLatin1String("chromium"))) return name;
    }
    return {};
}

void OsuWaveEngine::configureOsuDetect(bool detectClient, bool showMap, bool autoPause) {
    m_detectOsuClient = detectClient;
    m_showOsuMap = showMap;
    m_autoPauseOnOsu = autoPause;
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

static bool parseOsuFileFull(const QString &osuPath, QString &outTitle, QString &outDiff, QString &outBgFull, QString &outSetId, double &outDurationSec) {
    QFile f(osuPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) return false;
    QString tTitle, tArtist, tVer, tSetId, bgRel;
    bool inEvents = false, inObjects = false;
    qint64 lastObjMs = 0;

    while (!f.atEnd()) {
        const QByteArray line = f.readLine().trimmed();
        if (line.isEmpty()) continue;
        if (line.startsWith('[')) {
            inEvents = (line == "[Events]");
            inObjects = (line == "[HitObjects]");
            continue;
        }
        if (!inEvents && !inObjects) {
            if (line.startsWith("Title:")) tTitle = QString::fromUtf8(line.mid(6)).trimmed();
            else if (line.startsWith("Artist:")) tArtist = QString::fromUtf8(line.mid(7)).trimmed();
            else if (line.startsWith("Version:")) tVer = QString::fromUtf8(line.mid(8)).trimmed();
            else if (line.startsWith("BeatmapSetID:")) tSetId = QString::fromUtf8(line.mid(13)).trimmed();
        } else if (inEvents && bgRel.isEmpty() && line.startsWith("0,0,\"")) {
            const int q2 = line.indexOf('"', 5);
            if (q2 > 5) bgRel = QString::fromUtf8(line.mid(5, q2 - 5));
        } else if (inObjects) {
            const QList<QByteArray> parts = line.split(',');
            if (parts.size() >= 3) {
                const qint64 tMs = parts[2].toLongLong();
                if (tMs > lastObjMs) lastObjMs = tMs;
            }
        }
    }
    if (tTitle.isEmpty()) return false;
    outTitle = tArtist.isEmpty() ? tTitle : (tArtist + QStringLiteral(" - ") + tTitle);
    outDiff = tVer;
    outSetId = tSetId;
    outDurationSec = (lastObjMs > 0) ? (lastObjMs / 1000.0 + 2.0) : 0.0;
    if (!bgRel.isEmpty()) {
        const QString full = QFileInfo(osuPath).absolutePath() + QLatin1Char('/') + bgRel;
        if (QFile::exists(full)) outBgFull = full;
    }
    return true;
}

void OsuWaveEngine::pollOsuGame() {
    if (!m_detectOsuClient && !m_showOsuMap) {
        if (!m_osuClient.isEmpty() || !m_osuMapTitle.isEmpty() || m_osuPlaying) {
            m_osuClient.clear(); m_osuMapTitle.clear(); m_osuMapDiff.clear(); m_osuMapArt.clear();
            m_osuPlaying = false; m_osuPosSec = 0.0; m_osuLenSec = 0.0; m_osuPlayStartMs = 0; m_lastPosTickMs = 0; m_osuPaused = false;
            emit osuStateChanged(); emit osuPosChanged();
        }
        return;
    }

    const OsuState st = m_detector.poll();
    if (!st.running) {
        if (!m_osuClient.isEmpty() || !m_osuMapTitle.isEmpty() || m_osuPlaying) {
            m_osuClient.clear(); m_osuMapTitle.clear(); m_osuMapDiff.clear(); m_osuMapArt.clear();
            m_osuPlaying = false; m_osuPosSec = 0.0; m_osuLenSec = 0.0; m_osuPlayStartMs = 0; m_lastPosTickMs = 0; m_osuPaused = false;
            m_lastWindowTitle.clear(); m_wasOsuRunning = false;
            emit osuStateChanged(); emit osuPosChanged();
        }
        return;
    }

    if (m_autoPauseOnOsu && !m_wasOsuRunning && m_status == QLatin1String("Playing")) playPause();
    m_wasOsuRunning = true;

    QString mapTitle = m_osuMapTitle, mapDiff = m_osuMapDiff, mapArt = m_osuMapArt;
    double mapLen = m_osuLenSec;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();

    if (m_showOsuMap && st.playing) {
        if (st.windowTitle != m_lastWindowTitle) {
            m_lastWindowTitle = st.windowTitle;
            m_osuPlayStartMs = nowMs; m_lastPosTickMs = nowMs; m_lastAudioSoundMs = nowMs; m_osuPaused = false;
            m_osuPosSec = 0.0;
            mapTitle.clear(); mapDiff.clear(); mapArt.clear(); mapLen = 0.0;

            static const QRegularExpression rxWin(QStringLiteral("^osu!\\s+-\\s+(.+?)\\s+\\[(.+?)\\]$"));
            const auto m = rxWin.match(st.windowTitle);
            if (m.hasMatch()) {
                mapTitle = m.captured(1).trimmed();
                mapDiff = m.captured(2).trimmed();

                if (m_cachedSongsDir.isEmpty()) m_cachedSongsDir = findOsuSongsDir();
                if (!m_cachedSongsDir.isEmpty()) {
                    if (m_songSubDirs.isEmpty() || nowMs - m_songDirsScanMs > 20000) {
                        m_songSubDirs = QDir(m_cachedSongsDir).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
                        m_songDirsScanMs = nowMs;
                    }
                    const QString keyNorm = normalizeKey(mapTitle);
                    const QString diffNorm = normalizeKey(mapDiff);
                    for (const QString &sub : m_songSubDirs) {
                        if (!normalizeKey(sub).contains(keyNorm.left(20))) continue;
                        QDir sDir(m_cachedSongsDir + QLatin1Char('/') + sub);
                        for (const QString &of : sDir.entryList({QStringLiteral("*.osu")}, QDir::Files)) {
                            QString pt, pd, pbg, psid;
                            double plen = 0.0;
                            if (parseOsuFileFull(sDir.absoluteFilePath(of), pt, pd, pbg, psid, plen)) {
                                if (mapLen <= 0.0) mapLen = plen;
                                if (mapArt.isEmpty() && !pbg.isEmpty()) mapArt = resolveCoverByVal(QUrl::fromLocalFile(pbg).toString());
                                if (mapArt.isEmpty() && psid.toInt() > 0) mapArt = resolveCoverByVal(QStringLiteral("set:") + psid);
                                if (normalizeKey(pd) == diffNorm) {
                                    mapLen = plen;
                                    if (!pbg.isEmpty()) mapArt = resolveCoverByVal(QUrl::fromLocalFile(pbg).toString());
                                    break;
                                }
                            }
                        }
                        if (mapLen > 0.0) break;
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
            mapTitle.clear(); mapDiff.clear(); mapArt.clear(); mapLen = 0.0;
            m_osuPosSec = 0.0; m_osuPlayStartMs = 0; m_lastPosTickMs = 0; m_osuPaused = false; m_lastWindowTitle.clear();
            emit osuPosChanged();
        }
    }

    const QString finalClient = m_detectOsuClient ? st.clientName : QString();
    if (m_osuClient != finalClient || m_osuMapTitle != mapTitle || m_osuMapDiff != mapDiff ||
        m_osuMapArt != mapArt || m_osuPlaying != st.playing || qAbs(m_osuLenSec - mapLen) > 0.1) {
        m_osuClient = finalClient; m_osuMapTitle = mapTitle; m_osuMapDiff = mapDiff;
        m_osuMapArt = mapArt; m_osuPlaying = st.playing; m_osuLenSec = mapLen;
        emit osuStateChanged();
    }
}

void OsuWaveEngine::pollMpris() {
    pollOsuGame();

    const QString srv = findOsuWaveService();
    if (srv.isEmpty()) {
        if (!m_playerBus.isEmpty()) {
            m_playerBus.clear(); m_title = QStringLiteral("osu!wave"); m_artist.clear(); m_artUrl.clear();
            m_status = QStringLiteral("Stopped"); m_positionSec = 0.0; m_lengthSec = 0.0;
            emit metadataChanged(); emit positionChanged();
        }
        return;
    }
    QDBusInterface props(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.freedesktop.DBus.Properties"), QDBusConnection::sessionBus());
    QDBusReply<QVariant> stReply = props.call(QStringLiteral("Get"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("PlaybackStatus"));
    const QString newStatus = stReply.isValid() ? stReply.value().toString() : QStringLiteral("Stopped");
    QDBusReply<QVariant> posReply = props.call(QStringLiteral("Get"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Position"));
    const double newPos = posReply.isValid() ? (posReply.value().toLongLong() / 1000000.0) : 0.0;
    QDBusReply<QVariant> metaReply = props.call(QStringLiteral("Get"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Metadata"));

    QString newTitle = QStringLiteral("osu!wave"), newArtist;
    double newLen = 0.0;
    if (metaReply.isValid()) {
        const QVariantMap meta = qdbus_cast<QVariantMap>(metaReply.value());
        const QString t = meta.value(QStringLiteral("xesam:title")).toString().trimmed();
        if (!t.isEmpty()) newTitle = t;
        const QVariant artVar = meta.value(QStringLiteral("xesam:artist"));
        newArtist = artVar.typeId() == QMetaType::QStringList ? artVar.toStringList().join(QStringLiteral(", ")) : artVar.toString().trimmed();
        newLen = meta.value(QStringLiteral("mpris:length")).toLongLong() / 1000000.0;
    }
    const QString newArt = resolveCover(newArtist, newTitle);
    const bool metaDiff = (m_playerBus != srv || m_title != newTitle || m_artist != newArtist || m_artUrl != newArt || m_status != newStatus || qAbs(m_lengthSec - newLen) > 0.1);
    m_playerBus = srv; m_title = newTitle; m_artist = newArtist; m_artUrl = newArt; m_status = newStatus; m_lengthSec = newLen; m_positionSec = newPos;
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
    m_byKey.clear(); m_byFileHash.clear();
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

QString OsuWaveEngine::resolveCover(const QString &artist, const QString &title) {
    if (title.isEmpty() || title == QLatin1String("osu!wave")) return {};
    rebuildLibraryIndex();
    const QString tN = normalizeKey(title), aN = normalizeKey(artist);
    QString val = m_byKey.value(aN + QLatin1Char('|') + tN);
    if (val.isEmpty()) val = m_byKey.value(tN);
    return resolveCoverByVal(val);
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
    const QString srv = m_playerBus.isEmpty() ? findOsuWaveService() : m_playerBus;
    if (!srv.isEmpty()) QDBusInterface(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QDBusConnection::sessionBus()).call(QDBus::NoBlock, QStringLiteral("PlayPause"));
}
void OsuWaveEngine::nextTrack() {
    const QString srv = m_playerBus.isEmpty() ? findOsuWaveService() : m_playerBus;
    if (srv.isEmpty()) return;
    QDBusInterface iface(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QDBusConnection::sessionBus());
    iface.call(QDBus::NoBlock, QStringLiteral("Next"));
    if (m_lengthSec > 1.0) iface.call(QDBus::NoBlock, QStringLiteral("Seek"), static_cast<qint64>((m_lengthSec - 0.25 - m_positionSec) * 1000000.0));
}
void OsuWaveEngine::previousTrack() {
    const QString srv = m_playerBus.isEmpty() ? findOsuWaveService() : m_playerBus;
    if (srv.isEmpty()) return;
    QDBusInterface iface(srv, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"), QDBusConnection::sessionBus());
    iface.call(QDBus::NoBlock, QStringLiteral("Previous"));
    if (m_positionSec > 0) iface.call(QDBus::NoBlock, QStringLiteral("Seek"), static_cast<qint64>(-m_positionSec * 1000000.0));
}
void OsuWaveEngine::seekTo(double seconds) {
    const QString srv = m_playerBus.isEmpty() ? findOsuWaveService() : m_playerBus;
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
           << "\n[input]\nmethod=pipewire\nsource=fluideq_sink.monitor\nchannels=2\nautoconnect=2\n"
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
        for (const QByteArray &p : parts) next.append(p.toInt());
        int maxVal = 0;
        for (const QVariant &v : next) if (v.toInt() > maxVal) maxVal = v.toInt();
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
    m_processListText = procs.join(QLatin1Char('\n'));
    emit sysStatsChanged();
}