#pragma once
#include <QString>
#include <QtGlobal>

struct OsuState {
    bool running = false;
    QString clientName;
    bool playing = false;
    QString windowTitle;
};

class OsuDetector {
public:
    OsuState poll();
};
