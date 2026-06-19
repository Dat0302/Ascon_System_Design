#ifndef ASCON_H
#define ASCON_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

// ============================================================================
// 1. DEFINITIONS & CONFIGURATION
// ============================================================================

#ifndef ASCON_BASE_ADDR
#define ASCON_BASE_ADDR 0x80040000U 
#endif

#define REG32(addr)           (*((volatile uint32_t *)(addr)))
#define ASCON_WRITE(off, val) REG32(ASCON_BASE_ADDR + (off)) = (val)
#define ASCON_READ(off)       REG32(ASCON_BASE_ADDR + (off))

#define REG_CTRL            0x00 
#define REG_CONFIG          0x04 
#define REG_T_LENGTH        0x08 

#define REG_DATA_IN_0_L     0x10 
#define REG_DATA_IN_0_H     0x14 
#define REG_DATA_IN_1_L     0x18 
#define REG_DATA_IN_1_H     0x1C 
#define REG_DATA_IN_2_L     0x20 
#define REG_DATA_IN_2_H     0x24 
#define REG_DATA_IN_3_L     0x28 
#define REG_DATA_IN_3_H     0x2C 

#define REG_DATA_OUT_0_L    0x30 
#define REG_DATA_OUT_0_H    0x34 
#define REG_DATA_OUT_1_L    0x38 
#define REG_DATA_OUT_1_H    0x3C 

#define REG_KEY_BASE        0x40 
#define REG_NONCE_BASE      0x50 
#define REG_TAG_BASE        0x60 

#define ASCON_MODE_AEAD     0x00
#define ASCON_MODE_MAC      0x01
#define ASCON_MODE_PRF      0x02
#define ASCON_MODE_HASH     0x03

#define CTRL_START          (1 << 0)
#define CTRL_SEND_DATA      (1 << 1)
#define CTRL_OUT_ACK        (1 << 2)
#define CTRL_TAG_ACK        (1 << 3)

#define STATUS_READY        (1 << 0)
#define STATUS_OUT_VALID    (1 << 1)
#define STATUS_TAG_VALID    (1 << 2)

// ============================================================================
// 2. FUNCTION PROTOTYPES
// ============================================================================
void ascon_hw_init(uint8_t mode, const uint8_t *key, const uint8_t *nonce, uint32_t t_length);
static void hw_write_data64(uint32_t reg_l, uint32_t reg_h, uint64_t data);
static uint64_t hw_read_data64(uint32_t reg_l, uint32_t reg_h);

void ascon_hw_aead_process_ad(const uint8_t *ad, size_t len, bool ad_empty);
void ascon_hw_aead_encrypt(const uint8_t *pt, size_t len, uint8_t *ct, uint8_t *tag);
void ascon_hw_aead_decrypt(const uint8_t *ct, size_t len, uint8_t *pt, const uint8_t *expected_tag, bool *verified);

void ascon_hw_hash(const uint8_t *msg, size_t len, uint8_t *digest);
void ascon_hw_mac(const uint8_t *msg, size_t len, uint8_t *tag);
void ascon_hw_prf(const uint8_t *msg, size_t len, uint32_t t_length, uint8_t *out);

extern void debug_log(uint8_t id, uint64_t data);

// ============================================================================
// 3. HELPER FUNCTIONS
// ============================================================================
static void ascon_memcpy(void *dest, const void *src, size_t n) {
    uint8_t *d = (uint8_t *)dest;
    const uint8_t *s = (const uint8_t *)src;
    while (n--) *d++ = *s++;
}

static void wait_status(uint32_t mask) {
    while (!(ASCON_READ(REG_CTRL) & mask));
}

static uint64_t bytes_to_u64(const uint8_t *b, size_t len) {
    uint64_t res = 0;
    for (size_t i = 0; i < len && i < 8; i++) {
        res |= ((uint64_t)b[i]) << (56 - i * 8);
    }
    return res;
}

static void u64_to_bytes(uint64_t val, uint8_t *b) {
    for (int i = 0; i < 8; i++) {
        b[i] = (val >> (56 - i * 8)) & 0xFF;
    }
}

static void hw_write_data64(uint32_t reg_l, uint32_t reg_h, uint64_t data) {
    ASCON_WRITE(reg_l, (uint32_t)(data & 0xFFFFFFFF)); 
    ASCON_WRITE(reg_h, (uint32_t)(data >> 32));        
}

static uint64_t hw_read_data64(uint32_t reg_l, uint32_t reg_h) {
    uint32_t low  = ASCON_READ(reg_l);
    uint32_t high = ASCON_READ(reg_h);
    return ((uint64_t)high << 32) | low;
}

static void hw_config(uint8_t mode, bool is_ad, bool last, bool decrypt, bool ad_empty) {
    uint32_t val = (mode & 0x03)           | 
                   ((is_ad & 0x01) << 2)   | 
                   ((last & 0x01) << 3)    | 
                   ((decrypt & 0x01) << 4) | 
                   ((ad_empty & 0x01) << 5);
    ASCON_WRITE(REG_CONFIG, val);
}

// ============================================================================
// 4. CORE DRIVER IMPLEMENTATION
// ============================================================================

void ascon_hw_init(uint8_t mode, const uint8_t *key, const uint8_t *nonce, uint32_t t_length) {
    hw_config(mode, false, false, false, false);
    ASCON_WRITE(REG_T_LENGTH, t_length);

    if (key != NULL) {
        for(int i = 0; i < 4; i++) {
            uint32_t k_word = ((uint32_t)key[i*4]<<24) | ((uint32_t)key[i*4+1]<<16) | ((uint32_t)key[i*4+2]<<8) | key[i*4+3];
            ASCON_WRITE(REG_KEY_BASE + i*4, k_word);
        }
    }
    if (nonce != NULL) {
        for(int i = 0; i < 4; i++) {
            uint32_t n_word = ((uint32_t)nonce[i*4]<<24) | ((uint32_t)nonce[i*4+1]<<16) | ((uint32_t)nonce[i*4+2]<<8) | nonce[i*4+3];
            ASCON_WRITE(REG_NONCE_BASE + i*4, n_word);
        }
    }
    ASCON_WRITE(REG_CTRL, CTRL_START);
    wait_status(STATUS_READY);
}

// --- LUỒNG CHẠY AEAD PROCESS ASSOCIATED DATA ---
void ascon_hw_aead_process_ad(const uint8_t *ad, size_t len, bool ad_empty) {
    if (ad_empty) return; 

    size_t num_blocks = (len + 8) / 8;
    if (len == 0) num_blocks = 1;

    for (size_t i = 0; i < num_blocks; i++) {
        size_t offset = i * 8;
        size_t rem = (len > offset) ? (len - offset) : 0;
        uint64_t block = 0;
        bool is_last = (i == num_blocks - 1);

        if (rem >= 8) {
            block = bytes_to_u64(&ad[offset], 8);
        } else {
            for (size_t k = 0; k < rem; k++) {
                block |= ((uint64_t)ad[offset + k]) << (56 - k * 8);
            }
            // ĐÃ SỬA: Không pad 0x80 bằng phần mềm nữa, gửi độ dài xuống HW để HW tự làm!
            if (is_last) ASCON_WRITE(REG_T_LENGTH, rem);
        }

        hw_write_data64(REG_DATA_IN_0_L, REG_DATA_IN_0_H, block);
        hw_config(ASCON_MODE_AEAD, true, is_last, false, false);
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);
        wait_status(STATUS_READY);
    }
}

// --- LUỒNG CHẠY AEAD ENCRYPT ---
void ascon_hw_aead_encrypt(const uint8_t *pt, size_t len, uint8_t *ct, uint8_t *tag) {
    size_t num_blocks = (len + 8) / 8;
    if (len == 0) num_blocks = 1;

    for (size_t i = 0; i < num_blocks; i++) {
        size_t offset = i * 8;
        size_t rem = (len > offset) ? (len - offset) : 0;
        uint64_t block_in = 0;
        bool is_last = (i == num_blocks - 1);

        if (rem >= 8) {
            block_in = bytes_to_u64(&pt[offset], 8);
        } else {
            for (size_t k = 0; k < rem; k++) {
                block_in |= ((uint64_t)pt[offset + k]) << (56 - k * 8);
            }
            // ĐÃ SỬA: Báo độ dài cho HW tự xử lý padding
            if (is_last) ASCON_WRITE(REG_T_LENGTH, rem);
        }

        hw_write_data64(REG_DATA_IN_0_L, REG_DATA_IN_0_H, block_in);
        hw_config(ASCON_MODE_AEAD, false, is_last, false, false);
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);

        wait_status(STATUS_OUT_VALID);
        uint64_t block_out = hw_read_data64(REG_DATA_OUT_0_L, REG_DATA_OUT_0_H);
        
        ASCON_WRITE(REG_CTRL, CTRL_OUT_ACK);

        if (ct != NULL && rem > 0) {
            uint8_t tmp[8];
            u64_to_bytes(block_out, tmp);
            ascon_memcpy(&ct[offset], tmp, rem); 
        }
    }

    wait_status(STATUS_TAG_VALID);
    for(int i = 0; i < 4; i++) {
        uint32_t t = ASCON_READ(REG_TAG_BASE + i * 4);
        if (tag) {
            tag[i*4]   = t >> 24; tag[i*4+1] = t >> 16;
            tag[i*4+2] = t >> 8;  tag[i*4+3] = t;
        }
    }
    ASCON_WRITE(REG_CTRL, CTRL_TAG_ACK);
}

// --- LUỒNG CHẠY AEAD DECRYPT ---
void ascon_hw_aead_decrypt(const uint8_t *ct, size_t len, uint8_t *pt, const uint8_t *expected_tag, bool *verified) {
    size_t num_blocks = (len + 8) / 8;
    if (len == 0) num_blocks = 1;

    for (size_t i = 0; i < num_blocks; i++) {
        size_t offset = i * 8;
        size_t rem = (len > offset) ? (len - offset) : 0;
        uint64_t block_in = 0;
        bool is_last = (i == num_blocks - 1);

        if (rem >= 8) {
            block_in = bytes_to_u64(&ct[offset], 8);
        } else {
            for (size_t k = 0; k < rem; k++) {
                block_in |= ((uint64_t)ct[offset + k]) << (56 - k * 8);
            }
            // ĐÃ SỬA: Báo độ dài cho HW tự xử lý giải mã và trích xuất
            if (is_last) ASCON_WRITE(REG_T_LENGTH, rem);
        }

        hw_write_data64(REG_DATA_IN_0_L, REG_DATA_IN_0_H, block_in);
        hw_config(ASCON_MODE_AEAD, false, is_last, true, false); 
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);

        wait_status(STATUS_OUT_VALID);
        uint64_t block_out = hw_read_data64(REG_DATA_OUT_0_L, REG_DATA_OUT_0_H);
        ASCON_WRITE(REG_CTRL, CTRL_OUT_ACK);

        if (pt != NULL && rem > 0) {
            uint8_t tmp[8];
            u64_to_bytes(block_out, tmp);
            ascon_memcpy(&pt[offset], tmp, rem);
        }
    }

    wait_status(STATUS_TAG_VALID);
    uint8_t calculated_tag[16];
    for(int i = 0; i < 4; i++) {
        uint32_t t = ASCON_READ(REG_TAG_BASE + i * 4);
        calculated_tag[i*4]   = t >> 24; calculated_tag[i*4+1] = t >> 16;
        calculated_tag[i*4+2] = t >> 8;  calculated_tag[i*4+3] = t;
    }
    ASCON_WRITE(REG_CTRL, CTRL_TAG_ACK);

    if (verified != NULL && expected_tag != NULL) {
        *verified = true;
        for (int i = 0; i < 16; i++) {
            if (calculated_tag[i] != expected_tag[i]) {
                *verified = false;
                break;
            }
        }
    }
}

// ============================================================================
// Các nhóm HASH, MAC, PRF GIỮ NGUYÊN HOÀN TOÀN
// Lý do: HW không có mask động cho các luồng này nên SW vẫn phải tự pad 0x80
// ============================================================================
void ascon_hw_hash(const uint8_t *msg, size_t len, uint8_t *digest) {
    size_t num_blocks = (len + 8) / 8;
    if (len == 0) num_blocks = 1;
    ascon_hw_init(ASCON_MODE_HASH, NULL, NULL, 0);

    for (size_t i = 0; i < num_blocks; i++) {
        size_t offset = i * 8;
        size_t rem = (len > offset) ? (len - offset) : 0;
        uint64_t block = 0;

        if (rem >= 8) {
            block = bytes_to_u64(&msg[offset], 8);
        } else {
            for (size_t k = 0; k < rem; k++) {
                block |= ((uint64_t)msg[offset + k]) << (56 - k * 8);
            }
            block |= ((uint64_t)0x80) << (56 - rem * 8);
        }

        hw_write_data64(REG_DATA_IN_0_L, REG_DATA_IN_0_H, block);
        hw_config(ASCON_MODE_HASH, false, (i == num_blocks - 1), false, false);
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);
        
        if (i < num_blocks - 1) {
            wait_status(STATUS_READY); 
        }
    }

    for (int i = 0; i < 4; i++) {
        wait_status(STATUS_OUT_VALID);
        uint64_t block_out = hw_read_data64(REG_DATA_OUT_0_L, REG_DATA_OUT_0_H);
        ASCON_WRITE(REG_CTRL, CTRL_OUT_ACK);
        if (digest != NULL) {
            u64_to_bytes(block_out, &digest[i * 8]);
        }
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);
    }
}

void ascon_hw_mac(const uint8_t *msg, size_t len, uint8_t *tag) {
    size_t num_blocks = (len + 32) / 32; 
    if (len == 0) num_blocks = 1;

    for (size_t i = 0; i < num_blocks; i++) {
        size_t base_offset = i * 32;
        bool is_last_chunk = (i == num_blocks - 1);

        for (int b = 0; b < 4; b++) {
            size_t offset = base_offset + (b * 8);
            size_t rem = (len > offset) ? (len - offset) : 0;
            uint64_t chunk = 0;

            if (rem >= 8) {
                chunk = bytes_to_u64(&msg[offset], 8);
            } else if (rem > 0) {
                for (size_t k = 0; k < rem; k++) {
                    chunk |= ((uint64_t)msg[offset + k]) << (56 - k * 8);
                }
                chunk |= ((uint64_t)0x80) << (56 - rem * 8);
            } else {
                chunk = (b == 0 && len == 0) ? ((uint64_t)0x80 << 56) : 0;
            }

            uint32_t target_reg_l = REG_DATA_IN_0_L + (b * 8);
            uint32_t target_reg_h = REG_DATA_IN_0_H + (b * 8);
            hw_write_data64(target_reg_l, target_reg_h, chunk);
        }

        hw_config(ASCON_MODE_MAC, false, is_last_chunk, false, false);
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);
        
        if (!is_last_chunk) {
            wait_status(STATUS_READY); 
        } else {
            wait_status(STATUS_TAG_VALID); 
        }
    }

    for(int i = 0; i < 4; i++) {
        uint32_t t = ASCON_READ(REG_TAG_BASE + i * 4);
        if (tag) {
            tag[i*4]   = t >> 24; tag[i*4+1] = t >> 16;
            tag[i*4+2] = t >> 8;  tag[i*4+3] = t;
        }
    }
    ASCON_WRITE(REG_CTRL, CTRL_TAG_ACK);
}

void ascon_hw_prf(const uint8_t *msg, size_t len, uint32_t t_length, uint8_t *out) {
    size_t num_blocks = (len + 32) / 32;
    if (len == 0) num_blocks = 1;

    for (size_t i = 0; i < num_blocks; i++) {
        size_t base_offset = i * 32;
        bool is_last_chunk = (i == num_blocks - 1);

        for (int b = 0; b < 4; b++) {
            size_t offset = base_offset + (b * 8);
            size_t rem = (len > offset) ? (len - offset) : 0;
            uint64_t chunk = 0;

            if (rem >= 8) {
                chunk = bytes_to_u64(&msg[offset], 8);
            } else if (rem > 0) {
                for (size_t k = 0; k < rem; k++) {
                    chunk |= ((uint64_t)msg[offset + k]) << (56 - k * 8);
                }
                chunk |= ((uint64_t)0x80) << (56 - rem * 8);
            } else {
                chunk = (b == 0 && len == 0) ? ((uint64_t)0x80 << 56) : 0;
            }

            uint32_t target_reg_l = REG_DATA_IN_0_L + (b * 8);
            uint32_t target_reg_h = REG_DATA_IN_0_H + (b * 8);
            hw_write_data64(target_reg_l, target_reg_h, chunk);
        }

        hw_config(ASCON_MODE_PRF, false, is_last_chunk, false, false);
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);
        
        if (!is_last_chunk) {
            wait_status(STATUS_READY); 
        }
    }

    uint32_t bytes_squeezed = 0;
    while (bytes_squeezed < t_length) {
        wait_status(STATUS_OUT_VALID);
        
        uint64_t out0 = hw_read_data64(REG_DATA_OUT_0_L, REG_DATA_OUT_0_H);
        uint64_t out1 = hw_read_data64(REG_DATA_OUT_1_L, REG_DATA_OUT_1_H); 
        
        ASCON_WRITE(REG_CTRL, CTRL_OUT_ACK);

        if (out != NULL) {
            if (t_length - bytes_squeezed >= 8) {
                u64_to_bytes(out0, &out[bytes_squeezed]);
                bytes_squeezed += 8;
            } else {
                uint8_t tmp[8]; u64_to_bytes(out0, tmp);
                ascon_memcpy(&out[bytes_squeezed], tmp, t_length - bytes_squeezed);
                bytes_squeezed = t_length;
            }

            if (bytes_squeezed < t_length) {
                if (t_length - bytes_squeezed >= 8) {
                    u64_to_bytes(out1, &out[bytes_squeezed]);
                    bytes_squeezed += 8;
                } else {
                    uint8_t tmp[8]; u64_to_bytes(out1, tmp);
                    ascon_memcpy(&out[bytes_squeezed], tmp, t_length - bytes_squeezed);
                    bytes_squeezed = t_length;
                }
            }
        } else {
            bytes_squeezed += 16;
        }
        ASCON_WRITE(REG_CTRL, CTRL_SEND_DATA);
    }
}

// ============================================================================
// CÁC HÀM TỔNG BỌC
// ============================================================================
void ascon_all_mac_packet(const uint8_t *key, const uint8_t *message, size_t msg_len, uint8_t *tag_out) {
    ascon_hw_init(ASCON_MODE_MAC, key, NULL, 0);
    ascon_hw_mac(message, msg_len, tag_out);
}

void ascon_all_prf_packet(const uint8_t *key, const uint8_t *message, size_t msg_len, uint32_t t_length, uint8_t *output_buffer) {
    uint32_t t_length_bits = t_length * 8;
    ascon_hw_init(ASCON_MODE_PRF, key, NULL, t_length_bits);
    ascon_hw_prf(message, msg_len, t_length, output_buffer);
}

void ascon_all_hash_packet(const uint8_t *message, size_t msg_len, uint8_t *hash_out) {
    ascon_hw_init(ASCON_MODE_HASH, NULL, NULL, 0);
    ascon_hw_hash(message, msg_len, hash_out);
}

void ascon_all_aead_encrypt_packet(
    const uint8_t *key, const uint8_t *nonce,
    const uint8_t *ad, size_t ad_len,
    const uint8_t *plaintext, size_t pt_len,
    uint8_t *ciphertext_out, uint8_t *tag_out
) {
    ascon_hw_init(ASCON_MODE_AEAD, key, nonce, 0); 
    ascon_hw_aead_process_ad(ad, ad_len, (ad_len == 0));          
    ascon_hw_aead_encrypt(plaintext, pt_len, ciphertext_out, tag_out); 
}

bool ascon_all_aead_decrypt_packet(
    const uint8_t *key, const uint8_t *nonce,
    const uint8_t *ad, size_t ad_len,
    const uint8_t *ciphertext, size_t ct_len,
    uint8_t *plaintext_out, const uint8_t *tag_in       
) {
    bool is_valid = false;
    ascon_hw_init(ASCON_MODE_AEAD, key, nonce, 0); 
    ascon_hw_aead_process_ad(ad, ad_len, (ad_len == 0));          
    ascon_hw_aead_decrypt(ciphertext, ct_len, plaintext_out, tag_in, &is_valid); 
    return is_valid; 
}
#endif // ASCON_H