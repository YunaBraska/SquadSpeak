#pragma once

#include "desktop_notifications.hpp"

// Native banners obey authorization and Focus. Sound remains owned by AppFeedback.
namespace AppleNotifications {
DesktopNotifications::Platform platform();
}
