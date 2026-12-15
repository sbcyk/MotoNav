#pragma once
// 设备端地图块缓存：ffat 存块（type 5）、按槽显示/删除、容量上报。由 MotoNav.ino 按依赖顺序包含，仅编译一次。
#include <FFat.h>

#define CACHE_SLOT_MAX    256
#define CACHE_DIR         "/mc"
#define CACHE_TMP         "/mc/tmp.bin"
#define CACHE_CHUNK_BYTES 1024      // 每轮主循环写 1KB：实测平均约 11ms，最大约 100ms
#define CACHE_MAX_BYTES   480000    // 与手机端 RasterPacket.valid 上限一致

bool cacheReady = false;
bool cacheStoreActive = false;
int cacheStoreSlot = -1;
uint32_t cacheStoreTotal = 0, cacheStoreSent = 0;
File cacheStoreFile;

static void cachePath(int slot, char *out, size_t n) {
  snprintf(out, n, CACHE_DIR "/%d.bin", slot);
}

void cacheInit() {
  uint32_t t0 = millis();
  cacheReady = FFat.begin(true);
  if (cacheReady) {
    FFat.mkdir(CACHE_DIR);
    FFat.remove(CACHE_TMP);        // 上次写盘中断留下的临时文件不算有效块
  }
  Serial.printf("CACHE ffat ok=%d ms=%lu free=%u total=%u\n", cacheReady ? 1 : 0,
                (unsigned long)(millis() - t0),
                cacheReady ? (unsigned)(FFat.totalBytes() - FFat.usedBytes()) : 0,
                cacheReady ? (unsigned)FFat.totalBytes() : 0);
}

static bool cacheValidatePacket(const uint8_t *p, uint32_t len) {
  if (!p || len < 17 || len > CACHE_MAX_BYTES) return false;
  RasterHeader h;
  if (!rasterCheck(p, len, h, RASTER_MAX_PX, RASTER_BUF_BYTES)) return false;
  return h.dataEnd == len;
}

bool cacheStartStore(int slot, const uint8_t *p, uint32_t len) {
  if (!cacheReady || cacheStoreActive || slot < 0 || slot >= CACHE_SLOT_MAX) return false;
  if (!cacheValidatePacket(p, len)) return false;
  size_t total = FFat.totalBytes(), used = FFat.usedBytes();
  size_t freeBytes = total > used ? total - used : 0;
  char path[32]; cachePath(slot, path, sizeof(path));
  size_t existing = 0;
  File old = FFat.open(path, FILE_READ);
  if (old) { existing = old.size(); old.close(); }
  if (freeBytes + existing < (size_t)len + 4096) return false;   // 留 4KB 目录/FAT 余量
  FFat.remove(CACHE_TMP);
  cacheStoreFile = FFat.open(CACHE_TMP, FILE_WRITE);
  if (!cacheStoreFile) return false;
  cacheStoreActive = true; cacheStoreSlot = slot; cacheStoreTotal = len; cacheStoreSent = 0;
  return true;
}

static void cacheFailStore() {
  if (cacheStoreActive) cacheStoreFile.close();
  FFat.remove(CACHE_TMP);
  if (cacheStoreSlot >= 0) pendingCacheAck = "N,5," + String(cacheStoreSlot);
  Bulk &b = bulks[5];
  b.done = false; b.id = -1; b.got = 0; b.total = 0; b.parts = 0;
  memset(b.mask, 0, sizeof(b.mask));
  cacheStoreActive = false; cacheStoreSlot = -1; cacheStoreTotal = 0; cacheStoreSent = 0;
}

void cacheTick() {
  if (!cacheStoreActive) return;
  Bulk &b = bulks[5];
  if (!b.buf || cacheStoreTotal > b.cap) { cacheFailStore(); return; }
  uint32_t remain = cacheStoreTotal - cacheStoreSent;
  uint32_t n = remain < CACHE_CHUNK_BYTES ? remain : CACHE_CHUNK_BYTES;
  size_t wrote = cacheStoreFile.write(b.buf + cacheStoreSent, n);
  if (wrote != n) { cacheFailStore(); return; }
  cacheStoreSent += n;
  if (cacheStoreSent < cacheStoreTotal) return;
  cacheStoreFile.close();
  char path[32]; cachePath(cacheStoreSlot, path, sizeof(path));
  FFat.remove(path);               // FAT 的 rename 不覆盖已存在目标
  bool ok = FFat.rename(CACHE_TMP, path);
  if (!ok) { cacheFailStore(); return; }
  int slot = cacheStoreSlot;
  cacheStoreActive = false; cacheStoreSlot = -1; cacheStoreTotal = 0; cacheStoreSent = 0;
  b.done = true;
  pendingCacheAck = "K,5," + String(slot);
}

bool cacheShowSlot(int slot) {
  if (!cacheReady || slot < 0 || slot >= CACHE_SLOT_MAX) return false;
  if (pendingRasterWork.active) return false;
  Bulk &b = bulks[3];
  if (!b.buf) return false;
  if (b.got > 0 && b.got < b.parts) return false;    // bulks[3] 正在收实时栅格
  char path[32]; cachePath(slot, path, sizeof(path));
  File f = FFat.open(path, FILE_READ);
  if (!f) return false;
  size_t sz = f.size();
  if (sz < 17 || sz > CACHE_MAX_BYTES || sz > b.cap) { f.close(); return false; }
  size_t got = f.read(b.buf, sz);
  f.close();
  if (got != sz) return false;
  if (!cacheValidatePacket(b.buf, (uint32_t)sz)) return false;
  b.id = CACHE_SLOT_MAX + slot; b.total = (uint32_t)sz; b.parts = 1; b.got = 1; b.done = false;
  memset(b.mask, 0, sizeof(b.mask)); b.mask[0] = 1;
  if (!queueCachedRasterWork(b.buf, (uint32_t)sz, slot)) {
    b.id = -1; b.got = 0; b.total = 0; b.parts = 0; b.done = false;
    return false;
  }
  return true;
}

bool cacheDeleteSlot(int slot) {
  if (!cacheReady || slot < 0 || slot >= CACHE_SLOT_MAX) return false;
  if (cacheStoreActive && cacheStoreSlot == slot) return false;
  char path[32]; cachePath(slot, path, sizeof(path));
  if (!FFat.exists(path)) return true;
  return FFat.remove(path);
}

String cacheCapabilityReply() {
  if (!cacheReady) return "";
  uint32_t total = (uint32_t)FFat.totalBytes(), used = (uint32_t)FFat.usedBytes();
  return String("CAP,MC,1,") + String(total > used ? total - used : 0) + "," + String(total);
}
