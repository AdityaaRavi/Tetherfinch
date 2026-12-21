#pragma once
#include <stdint.h>
typedef struct LBUSB LBUSB;
int lb_prepare(void);
LBUSB *lb_open(void);
int lb_read(LBUSB *, uint8_t *bytes);
int lb_write(LBUSB *, const uint8_t *bytes, int length);
void lb_close(LBUSB *);
