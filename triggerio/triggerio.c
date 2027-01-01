// Alesis Trigger I/O (USB 13b2:0021) for modern macOS.
// Reads the device's standard USB MIDI interface and publishes it as a CoreMIDI source, "Trigger IO".
// Runs as a normal user program: no kernel extension, no admin rights.
//   triggerio              run the driver
//   triggerio --probe      show what macOS sees, then print incoming hits
//   triggerio --selftest   check the decoder, no hardware needed
#include <CoreFoundation/CoreFoundation.h>
#include <CoreMIDI/CoreMIDI.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <mach/mach_time.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

enum { VENDOR = 0x13b2, PRODUCT = 0x0021, MIDI_INTERFACE = 1, UNIQUE_ID = 0x54724947 };

typedef IOUSBInterfaceInterface300 **Interface;

static MIDIClientRef client;
static MIDIEndpointRef source;
static Interface usb;               // NULL while disconnected
static UInt8 inPipe, buffer[512];
static UInt32 readSize;
static int readErrors;
static IOReturn lastProblem;        // so a repeated problem is logged once
static bool probing;

// MIDI bytes in a 4-byte USB MIDI event, from its code index number. 0 means skip it.
static int midiLength(const UInt8 *event) {
    static const UInt8 length[16] = {0, 0, 2, 3, 3, 1, 2, 3, 3, 3, 3, 3, 2, 2, 3, 1};
    int cin = event[0] & 0x0f;
    if (cin >= 0x8 && cin <= 0xe && (event[1] >> 4) != cin) return 0;   // malformed
    return length[cin];
}

static void publish(const UInt8 *data, UInt32 size) {
    Byte storage[2048];
    MIDIPacketList *list = (MIDIPacketList *)storage;
    MIDIPacket *packet = MIDIPacketListInit(list);
    MIDITimeStamp now = mach_absolute_time();
    for (UInt32 i = 0; i + 4 <= size; i += 4) {
        int n = midiLength(data + i);
        if (n && packet) packet = MIDIPacketListAdd(list, sizeof storage, packet, now, n, data + i + 1);
    }
    if (list->numPackets) MIDIReceived(source, list);
}

static void disconnect(void) {
    if (!usb) return;
    CFRunLoopSourceRef events = (*usb)->GetInterfaceAsyncEventSource(usb);
    if (events) CFRunLoopRemoveSource(CFRunLoopGetCurrent(), events, kCFRunLoopDefaultMode);
    (*usb)->USBInterfaceClose(usb);
    (*usb)->Release(usb);
    usb = NULL;
    printf("Trigger I/O disconnected\n");
}

static void received(void *context, IOReturn result, void *size);

static void startRead(void) {
    IOReturn r = (*usb)->ReadPipeAsync(usb, inPipe, buffer, readSize, received, NULL);
    if (r != kIOReturnSuccess) {
        printf("USB read failed: 0x%08x\n", r);
        disconnect();
    }
}

static void received(void *context, IOReturn result, void *size) {
    (void)context;
    if (!usb) return;
    if (result == kIOReturnSuccess) {
        UInt32 n = (UInt32)(uintptr_t)size;
        readErrors = 0;
        if (probing && n) {
            printf("USB data:");
            for (UInt32 i = 0; i < n; i++) printf("%s%02x", i % 4 ? " " : "  ", buffer[i]);
            printf("\n");
        }
        publish(buffer, n);
    } else if (result == kIOReturnNoDevice || result == kIOReturnNotResponding
               || result == kIOReturnAborted || ++readErrors > 5) {
        printf("USB read ended: 0x%08x\n", result);
        disconnect();
        return;
    } else {
        (*usb)->ClearPipeStallBothEnds(usb, inPipe);
    }
    startRead();
}

static io_service_t findInterface(void) {
    int values[3] = {VENDOR, PRODUCT, MIDI_INTERFACE};
    CFStringRef keys[3] = {CFSTR("idVendor"), CFSTR("idProduct"), CFSTR("bInterfaceNumber")};
    CFMutableDictionaryRef want = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                            &kCFTypeDictionaryValueCallBacks);
    for (int i = 0; i < 3; i++) {
        CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &values[i]);
        CFDictionarySetValue(want, keys[i], n);
        CFRelease(n);
    }
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostInterface");
    CFDictionarySetValue(match, CFSTR(kIOPropertyMatchKey), want);
    CFRelease(want);
    return IOServiceGetMatchingService(kIOMainPortDefault, match);  // releases match
}

// Gets a USB interface object for a registry entry, or NULL.
static void *usbObject(io_service_t service, CFUUIDRef type, CFUUIDRef wanted, IOReturn *error) {
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score;
    void *object = NULL;
    *error = IOCreatePlugInInterfaceForService(service, type, kIOCFPlugInInterfaceID, &plugin, &score);
    if (*error != kIOReturnSuccess || !plugin) return NULL;
    (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(wanted), &object);
    IODestroyPlugInInterface(plugin);
    if (!object) *error = kIOReturnUnsupported;
    return object;
}

static IOReturn openInterface(io_service_t service) {
    IOReturn r;
    Interface i = usbObject(service, kIOUSBInterfaceUserClientTypeID, kIOUSBInterfaceInterfaceID300, &r);
    if (!i) return r;
    r = (*i)->USBInterfaceOpen(i);
    if (r != kIOReturnSuccess) {
        (*i)->Release(i);
        return r;
    }
    UInt8 count = 0;
    inPipe = 0;
    (*i)->GetNumEndpoints(i, &count);
    for (UInt8 p = 1; p <= count; p++) {
        UInt8 direction, number, type, interval;
        UInt16 packetSize;
        if ((*i)->GetPipeProperties(i, p, &direction, &number, &type, &packetSize, &interval) != kIOReturnSuccess) continue;
        if (probing) printf("Endpoint %d: %s, type %d, %d bytes\n", number, direction == kUSBIn ? "in" : "out", type, packetSize);
        if (direction == kUSBIn && (type == kUSBBulk || type == kUSBInterrupt) && packetSize && !inPipe) {
            inPipe = p;
            readSize = packetSize < sizeof buffer ? packetSize : sizeof buffer;
        }
    }
    CFRunLoopSourceRef events = NULL;
    r = inPipe ? (*i)->CreateInterfaceAsyncEventSource(i, &events) : kIOReturnNotFound;
    if (r != kIOReturnSuccess) {
        (*i)->USBInterfaceClose(i);
        (*i)->Release(i);
        return r;
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), events, kCFRunLoopDefaultMode);
    usb = i;
    readErrors = 0;
    return kIOReturnSuccess;
}

// Also runs on a timer, so plugging in later and reconnecting both work.
static void connectIfNeeded(CFRunLoopTimerRef timer, void *info) {
    (void)timer; (void)info;
    if (usb) return;
    io_service_t service = findInterface();
    IOReturn r = service ? openInterface(service) : kIOReturnNoDevice;
    if (service) IOObjectRelease(service);
    if (r == kIOReturnSuccess) {
        printf("Trigger I/O connected. Choose \"Trigger IO\" as the MIDI input in your music app.\n");
        startRead();
    } else if (r != lastProblem) {
        if (r == kIOReturnNoDevice) printf("Waiting for the Trigger I/O\n");
        else if (r == kIOReturnExclusiveAccess) printf("The Trigger I/O is in use by macOS or another copy of this program\n");
        else printf("Could not open the Trigger I/O: 0x%08x\n", r);
    }
    lastProblem = r;
}

static void showSources(void) {
    ItemCount n = MIDIGetNumberOfSources();
    printf("MIDI inputs macOS offers by itself: %lu\n", (unsigned long)n);
    for (ItemCount i = 0; i < n; i++) {
        CFStringRef name = NULL;
        char text[256] = "?";
        if (MIDIObjectGetStringProperty(MIDIGetSource(i), kMIDIPropertyDisplayName, &name) == noErr && name) {
            CFStringGetCString(name, text, sizeof text, kCFStringEncodingUTF8);
            CFRelease(name);
        }
        printf("  %s\n", text);
    }
}

// The full USB description can show why macOS ignores the device.
static void showDescriptor(void) {
    io_service_t service = findInterface();
    io_registry_entry_t parent = 0;
    if (!service) { printf("USB: Trigger I/O not found\n"); return; }
    IOReturn r = IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent);
    IOObjectRelease(service);
    if (r != kIOReturnSuccess) return;
    IOUSBDeviceInterface **device = usbObject(parent, kIOUSBDeviceUserClientTypeID, kIOUSBDeviceInterfaceID, &r);
    IOObjectRelease(parent);
    if (!device) { printf("USB description not readable: 0x%08x\n", r); return; }
    IOUSBConfigurationDescriptorPtr config = NULL;
    r = (*device)->GetConfigurationDescriptorPtr(device, 0, &config);
    if (r == kIOReturnSuccess && config) {
        const UInt8 *d = (const UInt8 *)config;
        int total = d[2] | d[3] << 8;
        printf("USB description, %d bytes:\n", total);
        for (int at = 0; at < total;) {
            int length = d[at] ? d[at] : total - at;
            if (length > total - at) length = total - at;
            for (int i = 0; i < length; i++) printf(" %02x", d[at + i]);
            printf("\n");
            at += length;
        }
    } else printf("USB description not readable: 0x%08x\n", r);
    (*device)->Release(device);
}

static int selftest(void) {
    static const struct { UInt8 event[4]; int length; } cases[] = {
        {{0x09, 0x99, 38, 100}, 3},         // note on, channel 10
        {{0x08, 0x89, 38, 0}, 3},           // note off
        {{0x0b, 0xb9, 4, 64}, 3},           // hi-hat pedal
        {{0x0c, 0xc9, 5, 0}, 2},            // program change
        {{0x0f, 0xf8, 0, 0}, 1},            // clock
        {{0x04, 0xf0, 0, 0}, 3},            // SysEx start
        {{0x05, 0xf7, 0, 0}, 1},            // SysEx end
        {{0, 0, 0, 0}, 0},                  // padding
        {{0x09, 0x00, 0, 0}, 0},            // malformed
    };
    int failed = 0;
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++)
        if (midiLength(cases[i].event) != cases[i].length) { printf("Case %zu failed\n", i); failed = 1; }
    printf(failed ? "Self-test failed\n" : "Self-test passed\n");
    return failed;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc == 2 && !strcmp(argv[1], "--selftest")) return selftest();
    if (argc == 2 && !strcmp(argv[1], "--probe")) probing = true;
    else if (argc > 1) { printf("Usage: triggerio [--probe | --selftest]\n"); return 2; }

    OSStatus st = MIDIClientCreate(CFSTR("Trigger IO driver"), NULL, NULL, &client);
    if (st != noErr) { printf("macOS's MIDI service is not available: %d\n", (int)st); return 1; }
    if (probing) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 3, false);    // let macOS claim the device first, if it can
        showSources();
        showDescriptor();
    }
    st = MIDISourceCreate(client, CFSTR("Trigger IO"), &source);
    if (st != noErr) { printf("Could not create the MIDI input: %d\n", (int)st); return 1; }
    MIDIObjectSetIntegerProperty(source, kMIDIPropertyUniqueID, UNIQUE_ID);     // music apps remember it by this
    MIDIObjectSetStringProperty(source, kMIDIPropertyManufacturer, CFSTR("Alesis"));

    connectIfNeeded(NULL, NULL);
    if (probing && usb) printf("Hit some pads. Press Control-C to stop.\n");
    CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 2, 2, 0, 0, connectIfNeeded, NULL);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopDefaultMode);
    CFRunLoopRun();
    return 0;
}
