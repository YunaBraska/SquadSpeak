#pragma once

#include <QtTypes>
#include <algorithm>

namespace squad {
// Driven by the existing voice clock. PCM silence is progress too. A successful
// open alone is not proof that the hardware is delivering or accepting samples.
class AudioStreamRecovery final {
public:
    void opened(qint64 now) { deadline_ = now + 2000; }
    void progress(qint64 now) { opened(now); delay_ = 500; }
    void failed(qint64 now) {
        deadline_ = now + delay_;
        delay_ = std::min(delay_ * 2, 30000);
    }
    void reset() { *this = {}; }
    [[nodiscard]] bool due(qint64 now) const { return deadline_ >= 0 && now >= deadline_; }
private:
    qint64 deadline_ = -1;
    int delay_ = 500;
};
}
