#include "CNVMeSMART.h"
#include <CoreFoundation/CFByteOrder.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>

// The SDK exposes the NVMe plug-in interface in a header outside the Swift IOKit module.
bool TorliReadNVMeHealth(io_service_t service, TorliDiskHealth *result) {
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    if (IOCreatePlugInInterfaceForService(service, kIONVMeSMARTUserClientTypeID,
        kIOCFPlugInInterfaceID, &plugin, &score) != kIOReturnSuccess || !plugin) return false;

    IONVMeSMARTInterface **smart = NULL;
    HRESULT status = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID),
                                              (LPVOID *)&smart);
    if (status != S_OK || !smart) {
        IODestroyPlugInInterface(plugin);
        return false;
    }

    NVMeSMARTData data = {0};
    IOReturn readStatus = (*smart)->SMARTReadData(smart, &data);
    (*smart)->Release(smart);
    IODestroyPlugInInterface(plugin);
    if (readStatus != kIOReturnSuccess) return false;

    result->percentageUsed = data.PERCENTAGE_USED;
    result->kelvin = CFSwapInt16LittleToHost(data.TEMPERATURE);
    result->writtenUnits = data.DATA_UNITS_WRITTEN[1] ? 0 : CFSwapInt64LittleToHost(data.DATA_UNITS_WRITTEN[0]);
    return true;
}
