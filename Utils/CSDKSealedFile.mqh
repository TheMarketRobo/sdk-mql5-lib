//+------------------------------------------------------------------+
//|                                               CSDKSealedFile.mqh |
//|                        Copyright 2025, TMKR Global, LLC          |
//|                                        https://themarketrobo.com |
//+------------------------------------------------------------------+
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#property copyright "Copyright 2025, TMKR Global, LLC"
#property link      "https://themarketrobo.com"
#property version   "1.00"

#ifndef TMKR_CSDK_SEALED_FILE_MQH
#define TMKR_CSDK_SEALED_FILE_MQH

//+------------------------------------------------------------------+
//| A sealed file keeps one text. Only the secret it was written with |
//| opens it, under the name it was written to, and only unchanged.   |
//|                                                                    |
//|   seal = HMAC-SHA256(secret, "1" + name + "|" + text), 32 bytes   |
//|   file = seal, then the text XOR a stream whose block n is        |
//|          HMAC-SHA256(secret, "2" + n + "|" + seal)                |
//|                                                                    |
//| The seal depends on the whole text, so two texts never share a    |
//| stream and no random number is needed. The secret has to be as    |
//| hard to guess as an API key is: nothing here slows guessing down. |
//|                                                                    |
//| All of it is plain MQL, the same in both dialects, and            |
//| tools/test-session-state.sh runs it against published examples.   |
//+------------------------------------------------------------------+

#define TMKR_SEAL_SIZE 32   // bytes of an HMAC-SHA256

const uint TMKR_SHA256_K[64] =
{
    0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
    0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
    0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
    0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
    0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
    0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
    0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
    0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2
};

uint TMKRRotateRight(const uint tmkr_x, const int tmkr_n)
{
    return (tmkr_x >> tmkr_n) | (tmkr_x << (32 - tmkr_n));
}

//+------------------------------------------------------------------+
//| SHA-256 (FIPS 180-4)                                              |
//+------------------------------------------------------------------+
void TMKRSha256(const uchar &tmkr_data[], uchar &tmkr_hash[])
{
    // The data, 0x80, zeros and the data's length in bits: whole blocks of 64 bytes
    int tmkr_size = ArraySize(tmkr_data);
    int tmkr_end  = (tmkr_size + 72) / 64 * 64;
    uchar tmkr_bytes[];
    ArrayResize(tmkr_bytes, tmkr_end);
    ArrayInitialize(tmkr_bytes, 0);
    ArrayCopy(tmkr_bytes, tmkr_data);
    tmkr_bytes[tmkr_size] = 0x80;
    for(int tmkr_i = 0; tmkr_i < 4; tmkr_i++)
        tmkr_bytes[tmkr_end - 1 - tmkr_i] = (uchar)(((uint)tmkr_size * 8) >> (8 * tmkr_i));

    uint tmkr_sum[8] = {0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19};
    uint tmkr_w[64];
    ArrayInitialize(tmkr_w, 0);
    for(int tmkr_at = 0; tmkr_at < tmkr_end; tmkr_at += 64)
    {
        for(int tmkr_i = 0; tmkr_i < 16; tmkr_i++)
        {
            int tmkr_from = tmkr_at + tmkr_i * 4;
            tmkr_w[tmkr_i] = ((uint)tmkr_bytes[tmkr_from] << 24)    | ((uint)tmkr_bytes[tmkr_from + 1] << 16) |
                             ((uint)tmkr_bytes[tmkr_from + 2] << 8) | (uint)tmkr_bytes[tmkr_from + 3];
        }
        for(int tmkr_i = 16; tmkr_i < 64; tmkr_i++)
        {
            uint tmkr_x = tmkr_w[tmkr_i - 15];
            uint tmkr_y = tmkr_w[tmkr_i - 2];
            tmkr_w[tmkr_i] = tmkr_w[tmkr_i - 16] + tmkr_w[tmkr_i - 7] +
                             (TMKRRotateRight(tmkr_x, 7) ^ TMKRRotateRight(tmkr_x, 18) ^ (tmkr_x >> 3)) +
                             (TMKRRotateRight(tmkr_y, 17) ^ TMKRRotateRight(tmkr_y, 19) ^ (tmkr_y >> 10));
        }

        uint tmkr_a = tmkr_sum[0], tmkr_b = tmkr_sum[1], tmkr_c = tmkr_sum[2], tmkr_d = tmkr_sum[3];
        uint tmkr_e = tmkr_sum[4], tmkr_f = tmkr_sum[5], tmkr_g = tmkr_sum[6], tmkr_h = tmkr_sum[7];
        for(int tmkr_i = 0; tmkr_i < 64; tmkr_i++)
        {
            uint tmkr_t1 = tmkr_h + (TMKRRotateRight(tmkr_e, 6) ^ TMKRRotateRight(tmkr_e, 11) ^ TMKRRotateRight(tmkr_e, 25)) +
                           ((tmkr_e & tmkr_f) ^ (~tmkr_e & tmkr_g)) + TMKR_SHA256_K[tmkr_i] + tmkr_w[tmkr_i];
            uint tmkr_t2 = (TMKRRotateRight(tmkr_a, 2) ^ TMKRRotateRight(tmkr_a, 13) ^ TMKRRotateRight(tmkr_a, 22)) +
                           ((tmkr_a & tmkr_b) ^ (tmkr_a & tmkr_c) ^ (tmkr_b & tmkr_c));
            tmkr_h = tmkr_g;
            tmkr_g = tmkr_f;
            tmkr_f = tmkr_e;
            tmkr_e = tmkr_d + tmkr_t1;
            tmkr_d = tmkr_c;
            tmkr_c = tmkr_b;
            tmkr_b = tmkr_a;
            tmkr_a = tmkr_t1 + tmkr_t2;
        }
        tmkr_sum[0] += tmkr_a;
        tmkr_sum[1] += tmkr_b;
        tmkr_sum[2] += tmkr_c;
        tmkr_sum[3] += tmkr_d;
        tmkr_sum[4] += tmkr_e;
        tmkr_sum[5] += tmkr_f;
        tmkr_sum[6] += tmkr_g;
        tmkr_sum[7] += tmkr_h;
    }

    ArrayResize(tmkr_hash, 32);
    for(int tmkr_i = 0; tmkr_i < 32; tmkr_i++)
        tmkr_hash[tmkr_i] = (uchar)(tmkr_sum[tmkr_i / 4] >> (24 - 8 * (tmkr_i % 4)));
}

//+------------------------------------------------------------------+
//| HMAC-SHA256 (RFC 2104)                                            |
//+------------------------------------------------------------------+
void TMKRHmacSha256(const uchar &tmkr_key[], const uchar &tmkr_data[], uchar &tmkr_mac[])
{
    // The key as one block: a longer one is hashed first, a shorter one is filled up with zeros
    uchar tmkr_block[];
    if(ArraySize(tmkr_key) > 64) TMKRSha256(tmkr_key, tmkr_block);
    else                         ArrayCopy(tmkr_block, tmkr_key);
    int tmkr_used = ArraySize(tmkr_block);
    ArrayResize(tmkr_block, 64);

    uchar tmkr_inner[];
    uchar tmkr_outer[];
    uchar tmkr_hash[];
    ArrayResize(tmkr_inner, 64);
    ArrayResize(tmkr_outer, 64);
    for(int tmkr_i = 0; tmkr_i < 64; tmkr_i++)
    {
        if(tmkr_i >= tmkr_used) tmkr_block[tmkr_i] = 0;
        tmkr_inner[tmkr_i] = (uchar)(tmkr_block[tmkr_i] ^ 0x36);
        tmkr_outer[tmkr_i] = (uchar)(tmkr_block[tmkr_i] ^ 0x5C);
    }
    ArrayCopy(tmkr_inner, tmkr_data, 64);
    TMKRSha256(tmkr_inner, tmkr_hash);
    ArrayCopy(tmkr_outer, tmkr_hash, 64);
    TMKRSha256(tmkr_outer, tmkr_mac);
}

//+------------------------------------------------------------------+
//| The bytes of a text: UTF-8, without a closing 0                   |
//+------------------------------------------------------------------+
void TMKRTextToBytes(const string tmkr_text, uchar &tmkr_bytes[])
{
    int tmkr_count = StringToCharArray(tmkr_text, tmkr_bytes, 0, -1, CP_UTF8);   // all of it; WHOLE_ARRAY is 0 in MQL4
    if(tmkr_count > 0 && tmkr_bytes[tmkr_count - 1] == 0)
        tmkr_count--;
    ArrayResize(tmkr_bytes, tmkr_count);
}

//+------------------------------------------------------------------+
//| HMAC-SHA256(secret, label + bytes)                                |
//+------------------------------------------------------------------+
void TMKRSecretMac(const string tmkr_secret, const string tmkr_label, const uchar &tmkr_bytes[], uchar &tmkr_mac[])
{
    uchar tmkr_key[];
    uchar tmkr_data[];
    TMKRTextToBytes(tmkr_secret, tmkr_key);
    TMKRTextToBytes(tmkr_label, tmkr_data);
    ArrayCopy(tmkr_data, tmkr_bytes, ArraySize(tmkr_data));
    TMKRHmacSha256(tmkr_key, tmkr_data, tmkr_mac);
}

//+------------------------------------------------------------------+
//| Enciphers a text's bytes, or deciphers them: it is the same step  |
//+------------------------------------------------------------------+
void TMKRSealCipher(const string tmkr_secret, const uchar &tmkr_seal[], uchar &tmkr_bytes[])
{
    uchar tmkr_stream[];
    for(int tmkr_i = 0; tmkr_i < ArraySize(tmkr_bytes); tmkr_i++)
    {
        int tmkr_at = tmkr_i % TMKR_SEAL_SIZE;
        if(tmkr_at == 0)
            TMKRSecretMac(tmkr_secret, "2" + IntegerToString(tmkr_i / TMKR_SEAL_SIZE) + "|", tmkr_seal, tmkr_stream);
        tmkr_bytes[tmkr_i] = (uchar)(tmkr_bytes[tmkr_i] ^ tmkr_stream[tmkr_at]);
    }
}

//+------------------------------------------------------------------+
//| Writes a text to a sealed file. False: there is no such file now. |
//+------------------------------------------------------------------+
bool TMKRSealedWrite(const string tmkr_name, const string tmkr_secret, const string tmkr_text)
{
    uchar tmkr_seal[];
    uchar tmkr_bytes[];
    TMKRTextToBytes(tmkr_text, tmkr_bytes);
    TMKRSecretMac(tmkr_secret, "1" + tmkr_name + "|", tmkr_bytes, tmkr_seal);
    TMKRSealCipher(tmkr_secret, tmkr_seal, tmkr_bytes);

    int tmkr_handle = FileOpen(tmkr_name, FILE_WRITE | FILE_BIN);
    if(tmkr_handle == INVALID_HANDLE)
        return false;
    uint tmkr_written = FileWriteArray(tmkr_handle, tmkr_seal);
    tmkr_written += FileWriteArray(tmkr_handle, tmkr_bytes);
    FileClose(tmkr_handle);
    if(tmkr_written == (uint)(ArraySize(tmkr_seal) + ArraySize(tmkr_bytes)))
        return true;
    FileDelete(tmkr_name);
    return false;
}

//+------------------------------------------------------------------+
//| The text of a sealed file. "": this secret opens no such file.    |
//+------------------------------------------------------------------+
string TMKRSealedRead(const string tmkr_name, const string tmkr_secret)
{
    int tmkr_handle = FileOpen(tmkr_name, FILE_READ | FILE_BIN);
    if(tmkr_handle == INVALID_HANDLE)
        return "";
    uchar tmkr_file[];
    FileReadArray(tmkr_handle, tmkr_file);
    FileClose(tmkr_handle);
    if(ArraySize(tmkr_file) < TMKR_SEAL_SIZE)
        return "";

    uchar tmkr_seal[];
    uchar tmkr_bytes[];
    uchar tmkr_expected[];
    ArrayCopy(tmkr_seal, tmkr_file, 0, 0, TMKR_SEAL_SIZE);
    ArrayCopy(tmkr_bytes, tmkr_file, 0, TMKR_SEAL_SIZE);
    TMKRSealCipher(tmkr_secret, tmkr_seal, tmkr_bytes);
    TMKRSecretMac(tmkr_secret, "1" + tmkr_name + "|", tmkr_bytes, tmkr_expected);
    for(int tmkr_i = 0; tmkr_i < TMKR_SEAL_SIZE; tmkr_i++)
        if(tmkr_seal[tmkr_i] != tmkr_expected[tmkr_i])
            return "";
    return CharArrayToString(tmkr_bytes, 0, ArraySize(tmkr_bytes), CP_UTF8);
}

//+------------------------------------------------------------------+
//| A part for a file's name: each secret has its own, and it says    |
//| nothing about the secret                                          |
//+------------------------------------------------------------------+
string TMKRFileId(const string tmkr_secret)
{
    uchar tmkr_none[];
    uchar tmkr_mac[];
    TMKRSecretMac(tmkr_secret, "3", tmkr_none, tmkr_mac);
    string tmkr_id = "";
    for(int tmkr_i = 0; tmkr_i < 8; tmkr_i++)
        tmkr_id += StringFormat("%02x", tmkr_mac[tmkr_i]);
    return tmkr_id;
}

//+------------------------------------------------------------------+
//| Writes zeros over all of a file, then deletes it                  |
//+------------------------------------------------------------------+
void TMKRFileWipe(const string tmkr_name)
{
    int tmkr_handle = FileOpen(tmkr_name, FILE_READ | FILE_WRITE | FILE_BIN);   // FILE_WRITE alone would empty it first
    if(tmkr_handle != INVALID_HANDLE)
    {
        uchar tmkr_zeros[];
        ArrayResize(tmkr_zeros, (int)FileSize(tmkr_handle));
        ArrayInitialize(tmkr_zeros, 0);
        FileSeek(tmkr_handle, 0, SEEK_SET);
        FileWriteArray(tmkr_handle, tmkr_zeros);
        FileFlush(tmkr_handle);
        FileClose(tmkr_handle);
    }
    FileDelete(tmkr_name);
}

#endif
//+------------------------------------------------------------------+
