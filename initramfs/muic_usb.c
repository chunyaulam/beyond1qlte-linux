/*
 * muic_usb.c - Switch MAX77705 MUIC USB D+/D- lines to AP (SM-G9730 / beyond1qlte).
 *
 * Implements the full 4-step protocol verified on SM8150 beyond2q:
 *   1) Read HW_REV / FW_REV (0x00 / 0x01) from MUIC I2C slave 0x25 (NOT 0x66)
 *   2) Send OPCODE_FW_CLEAR (0x70) to flush any stuck ABL opcode queue
 *   3) Send OPCODE_CONTROL1_WRITE (0x06) = COM_USB (0x09) (fallback COM_USB_CP 0xa4)
 *   4) Verify with OPCODE_CONTROL1_READ (0x05)
 * If step 3 fails, reset the USBC block (reg 0x80 = 0x0f), wait 200ms, and retry.
 */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define MUIC_ADDR               0x25
#define REG_HW_REV              0x00
#define REG_FW_REV              0x01
#define REG_UIC_INT             0x02
#define REG_OPCODE              0x21
#define REG_OPCODE_END          0x41
#define REG_OPCODE_RES          0x51
#define REG_MUIC_RESET          0x80
#define UIC_INT_APCMD_RES       0x80

#define OPCODE_CONTROL1_READ    0x05
#define OPCODE_CONTROL1_WRITE   0x06
#define OPCODE_FW_CLEAR         0x70

#define CTRL1_COM_USB           0x09
#define CTRL1_COM_USB_CP        0xa4

static int i2c_write_bytes(int fd, uint8_t reg, const uint8_t *data, uint16_t len) {
    uint8_t buf[33];
    if (len > 32) return -EINVAL;
    buf[0] = reg;
    if (len > 0) memcpy(&buf[1], data, len);

    struct i2c_msg msg = {
        .addr = MUIC_ADDR,
        .flags = 0,
        .len = (uint16_t)(len + 1),
        .buf = buf,
    };
    struct i2c_rdwr_ioctl_data rdwr = { .msgs = &msg, .nmsgs = 1 };
    return (ioctl(fd, I2C_RDWR, &rdwr) < 0) ? -errno : 0;
}

static int i2c_read_bytes(int fd, uint8_t reg, uint8_t *data, uint16_t len) {
    struct i2c_msg msgs[2] = {
        { .addr = MUIC_ADDR, .flags = 0, .len = 1, .buf = &reg },
        { .addr = MUIC_ADDR, .flags = I2C_M_RD, .len = len, .buf = data },
    };
    struct i2c_rdwr_ioctl_data rdwr = { .msgs = msgs, .nmsgs = 2 };
    return (ioctl(fd, I2C_RDWR, &rdwr) < 0) ? -errno : 0;
}

static int probe_muic_on(const char *path) {
    int fd = open(path, O_RDWR);
    if (fd < 0) return -1;
    uint8_t hw = 0;
    int r = i2c_read_bytes(fd, REG_HW_REV, &hw, 1);
    close(fd);
    return (r == 0) ? 0 : -1;
}

static int find_i2c_dev(char *out, size_t out_sz) {
    DIR *d = opendir("/sys/bus/i2c/devices");
    if (d) {
        struct dirent *de;
        while ((de = readdir(d)) != NULL) {
            if (strncmp(de->d_name, "i2c-", 4) != 0) continue;
            char linkpath[320];
            int n = snprintf(linkpath, sizeof(linkpath), "/sys/bus/i2c/devices/%s", de->d_name);
            if (n < 0 || (size_t)n >= sizeof(linkpath)) continue;
            char *resolved = realpath(linkpath, NULL);
            if (resolved) {
                int match = (strstr(resolved, "890000.i2c") != NULL);
                free(resolved);
                if (match) {
                    int m = snprintf(out, out_sz, "/dev/%s", de->d_name);
                    if (m >= 0 && (size_t)m < out_sz && access(out, R_OK | W_OK) == 0) {
                        closedir(d);
                        return 0;
                    }
                }
            }
        }
        closedir(d);
    }
    for (int i = 0; i < 16; i++) {
        char cand[32];
        snprintf(cand, sizeof(cand), "/dev/i2c-%d", i);
        if (access(cand, R_OK | W_OK) == 0 && probe_muic_on(cand) == 0) {
            int m = snprintf(out, out_sz, "%s", cand);
            if (m >= 0 && (size_t)m < out_sz) return 0;
        }
    }
    return -1;
}

static int muic_exec(int fd, uint8_t opcode, const uint8_t *wdata, uint16_t wlen,
                     uint8_t *res, uint16_t res_len, int timeout_ms, int attempts) {
    if (wlen > 31) return -EINVAL;
    for (int a = 0; a < attempts; a++) {
        uint8_t stale = 0, intr = 0;
        uint8_t payload[32];
        uint8_t strobe = 0x00;

        memset(res, 0, res_len);
        (void)i2c_read_bytes(fd, REG_UIC_INT, &stale, 1);

        payload[0] = opcode;
        if (wlen > 0 && wdata) memcpy(&payload[1], wdata, wlen);

        int ret = i2c_write_bytes(fd, REG_OPCODE, payload, (uint16_t)(wlen + 1));
        if (ret) {
            fprintf(stderr, "muic_usb: op=0x%02x write failed (%d) try %d/%d\n",
                    opcode, ret, a + 1, attempts);
            usleep(20000);
            continue;
        }
        ret = i2c_write_bytes(fd, REG_OPCODE_END, &strobe, 1);
        if (ret) {
            fprintf(stderr, "muic_usb: op=0x%02x strobe failed (%d) try %d/%d\n",
                    opcode, ret, a + 1, attempts);
            usleep(20000);
            continue;
        }

        int got = 0;
        int polls = (timeout_ms + 9) / 10;
        for (int p = 0; p < polls; p++) {
            usleep(10000);
            if (i2c_read_bytes(fd, REG_UIC_INT, &intr, 1) == 0 && (intr & UIC_INT_APCMD_RES)) {
                got = 1;
                break;
            }
        }

        ret = i2c_read_bytes(fd, REG_OPCODE_RES, res, res_len);
        if (ret == 0 && got && res[0] == opcode) {
            return 0;
        }
        fprintf(stderr, "muic_usb: op=0x%02x got=%d ret=%d res0=0x%02x try %d/%d\n",
                opcode, got, ret, res[0], a + 1, attempts);
    }
    return -EIO;
}

static int try_switch_ctrl1(int fd, uint8_t target) {
    uint8_t res[2] = {0, 0};
    if (muic_exec(fd, OPCODE_CONTROL1_WRITE, &target, 1, res, 1, 2000, 3) != 0) {
        return -EIO;
    }
    printf("muic_usb: write ctrl1=0x%02x ack=0x%02x\n", target, res[0]);

    memset(res, 0, sizeof(res));
    if (muic_exec(fd, OPCODE_CONTROL1_READ, NULL, 0, res, 2, 1500, 2) == 0) {
        printf("muic_usb: verify ctrl1=0x%02x (expected 0x%02x)\n", res[1], target);
        return (res[1] == target) ? 0 : -EIO;
    }
    printf("muic_usb: ctrl1 write acked, readback unavailable\n");
    return 0;
}

static int do_switch_sequence(int fd) {
    uint8_t res[2] = {0, 0};
    (void)muic_exec(fd, OPCODE_FW_CLEAR, NULL, 0, res, 1, 300, 1);
    printf("muic_usb: fw_clear(0x70) res0=0x%02x\n", res[0]);

    if (try_switch_ctrl1(fd, CTRL1_COM_USB) == 0) return 0;
    fprintf(stderr, "muic_usb: COM_USB(0x09) failed, trying COM_USB_CP(0xa4)\n");
    return try_switch_ctrl1(fd, CTRL1_COM_USB_CP);
}

int main(void) {
    char dev[320];
    int found = 0;
    for (int i = 0; i < 10; i++) {
        if (find_i2c_dev(dev, sizeof(dev)) == 0) {
            found = 1;
            break;
        }
        usleep(500000);
    }
    if (!found) {
        fprintf(stderr, "muic_usb: no responsive MUIC(0x25) / 890000.i2c found\n");
        return 0;
    }

    int fd = open(dev, O_RDWR);
    if (fd < 0) {
        fprintf(stderr, "muic_usb: open %s failed: %s\n", dev, strerror(errno));
        return 0;
    }

    uint8_t hw = 0, fw = 0;
    int r1 = i2c_read_bytes(fd, REG_HW_REV, &hw, 1);
    int r2 = i2c_read_bytes(fd, REG_FW_REV, &fw, 1);
    printf("muic_usb: %s addr=0x%02x HW_REV=0x%02x(r=%d) FW_REV=0x%02x(r=%d)\n",
           dev, MUIC_ADDR, hw, r1, fw, r2);

    if (do_switch_sequence(fd) != 0) {
        uint8_t rst = 0x0f;
        fprintf(stderr, "muic_usb: resetting USBC block (0x80=0x0f) and retrying\n");
        (void)i2c_write_bytes(fd, REG_MUIC_RESET, &rst, 1);
        usleep(200000);
        if (do_switch_sequence(fd) == 0) {
            printf("muic_usb: switch succeeded after USBC reset\n");
        } else {
            fprintf(stderr, "muic_usb: switch still failed after USBC reset\n");
        }
    }

    close(fd);
    return 0;
}
