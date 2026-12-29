#pragma once
#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint8_t percentageUsed;
    uint16_t kelvin;
    uint64_t writtenUnits;
} TorliDiskHealth;

bool TorliReadNVMeHealth(uint32_t service, TorliDiskHealth *result);
