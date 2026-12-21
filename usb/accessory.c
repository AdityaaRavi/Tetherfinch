#include "accessory.h"
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef IOUSBDeviceInterface500 **Device;
typedef IOUSBInterfaceInterface500 **Interface;
struct LBUSB { Interface iface; UInt8 in, out; };

static void *plugin(io_service_t service, CFUUIDRef type, CFUUIDRef uuid) {
    IOCFPlugInInterface **p = NULL;
    SInt32 score = 0;
    void *result = NULL;
    if (IOCreatePlugInInterfaceForService(service,type,kIOCFPlugInInterfaceID,&p,&score) == 0 && p) {
        (*p)->QueryInterface(p, CFUUIDGetUUIDBytes(uuid), &result);
        (*p)->Release(p);
    }
    return result;
}

static int control(Device dev, int req, int index, void *buffer, int length) {
    IOUSBDevRequestTO r = {.bmRequestType=req==51?0xc0:0x40, .bRequest=req, .wIndex=index,
        .wLength=length, .pData=buffer, .noDataTimeout=1000, .completionTimeout=1500};
    IOReturn result = (*dev)->DeviceRequestTO(dev,&r);
    if (result) fprintf(stderr,"AOA request %d: 0x%x\n",req,result);
    return !result && r.wLenDone == length;
}

// Limit negotiation to Android phone vendors and never choose between multiple phones.
static Device findPhone(int *mode) {
    io_iterator_t it = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching(kIOUSBDeviceClassName),&it)) return NULL;
    Device found = NULL;
    io_service_t service;
    *mode = 0;
    while ((service=IOIteratorNext(it))) {
        Device dev = plugin(service,kIOUSBDeviceUserClientTypeID,kIOUSBDeviceInterfaceID500);
        IOObjectRelease(service);
        if (!dev) continue;
        UInt16 vid = 0, pid = 0;
        (*dev)->GetDeviceVendor(dev,&vid);
        (*dev)->GetDeviceProduct(dev,&pid);
        int accessory = vid==0x18d1 && (pid==0x2d00 || pid==0x2d01);
        int phone = (vid==0x04e8 && (pid & 0xff00)==0x6800) ||
                    (vid==0x18d1 && (pid & 0xff00)==0x4e00);
        if (!accessory && !phone) { (*dev)->Release(dev); continue; }
        if (found) {
            (*dev)->Release(dev);
            (*found)->Release(found);
            found = NULL;
            *mode = -1;
            break;
        }
        found = dev;
        *mode = accessory ? 2 : 1;
    }
    IOObjectRelease(it);
    return found;
}

int lb_prepare(void) {
    int mode = 0;
    Device dev = findPhone(&mode);
    if (!dev) return mode;
    if (mode == 2) { (*dev)->Release(dev); return 2; }
    UInt16 protocol = 0;
    int ok = control(dev,51,0,&protocol,2) && protocol >= 1;
    char *strings[] = {"Tetherfinch","Tetherfinch USB","Wired camera for macOS","1.0"};
    for (int i=0;ok && i<4;i++) ok = control(dev,52,i,strings[i],strlen(strings[i])+1);
    if (ok) ok = control(dev,53,0,NULL,0);
    (*dev)->Release(dev);
    return ok ? 1 : -2;
}

LBUSB *lb_open(void) {
    int mode = 0;
    Device dev = findPhone(&mode);
    if (!dev) return NULL;
    IOUSBFindInterfaceRequest match = {0xff,0xff,0,kIOUSBFindInterfaceDontCare};
    io_iterator_t it = 0;
    if (mode == 2) (*dev)->CreateInterfaceIterator(dev,&match,&it);
    (*dev)->Release(dev);
    if (!it) return NULL;
    io_service_t service = IOIteratorNext(it);
    IOObjectRelease(it);
    if (!service) return NULL;
    Interface iface = plugin(service,kIOUSBInterfaceUserClientTypeID,kIOUSBInterfaceInterfaceID500);
    IOObjectRelease(service);
    if (!iface) return NULL;
    IOReturn result = (*iface)->USBInterfaceOpen(iface);
    if (result) {
        fprintf(stderr,"USBInterfaceOpen: 0x%x\n",result);
        (*iface)->Release(iface);
        return NULL;
    }
    LBUSB *usb = calloc(1,sizeof(*usb));
    usb->iface = iface;
    UInt8 count = 0;
    (*iface)->GetNumEndpoints(iface,&count);
    for (int i=1;i<=count;i++) {
        UInt8 direction, number, type, interval;
        UInt16 size;
        if ((*iface)->GetPipeProperties(iface,i,&direction,&number,&type,&size,&interval) || type!=kUSBBulk) continue;
        if (direction==kUSBIn) usb->in=i;
        if (direction==kUSBOut) usb->out=i;
    }
    if (usb->in && usb->out) return usb;
    lb_close(usb);
    return NULL;
}

int lb_read(LBUSB *u, uint8_t *bytes) {
    UInt32 count=16384;
    IOReturn r=(*u->iface)->ReadPipeTO(u->iface,u->in,bytes,&count,1000,1500);
    if (r==kIOReturnTimeout || r==kIOUSBTransactionTimeout) return 0;
    return r ? -1 : (int)count;
}
int lb_write(LBUSB *u, const uint8_t *bytes, int length) {
    return (*u->iface)->WritePipeTO(u->iface,u->out,(void*)bytes,length,500,1000)==0;
}
void lb_close(LBUSB *u) {
    (*u->iface)->USBInterfaceClose(u->iface);
    (*u->iface)->Release(u->iface);
    free(u);
}
