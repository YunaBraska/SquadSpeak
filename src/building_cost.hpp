#pragma once

// Resources are indivisible. Round each currency down once, including upgrades.
constexpr int buildingRefund(int invested) { return invested * 3 / 4; }
