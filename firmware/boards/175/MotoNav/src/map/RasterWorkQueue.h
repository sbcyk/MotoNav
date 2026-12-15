#pragma once
#include "../../RasterWork.h"

RasterWork pendingRasterWork;
int pendingRasterId=-1,pendingRasterTheme=-1;
uint32_t pendingRasterEpoch=0;
bool pendingRasterKeep=false,pendingRasterCarry=false;
int pendingRasterSource=0,pendingRasterSlot=-1;   // v2.10：0=实时 type3，1=设备缓存槽显示

void cancelPendingRaster() {
  if(pendingRasterWork.active) {
    Bulk &b=bulks[3];
    if(b.id==pendingRasterId){b.done=false;b.got=0;memset(b.mask,0,sizeof(b.mask));}
  }
  rasterWorkCancel(pendingRasterWork);
  pendingRasterSource=0; pendingRasterSlot=-1;
}
bool queueRasterWorkImpl(const uint8_t *p,uint32_t len,int id,int source,int slot) {
  RasterHeader next;
  if(!rasterCheck(p,len,next,RASTER_MAX_PX,RASTER_BUF_BYTES))return false;
  if(next.dataEnd!=len)return parseRaster(p,len); // Existing optional geometry extension.
  if(!rasterBackBuf)rasterBackBuf=(uint8_t *)ps_malloc(RASTER_BUF_BYTES);
  if(!rasterBackBuf)return false;
  RasterHeader old=currentRasterHeader();
  pendingRasterKeep=canKeepRaster(old,next);
  pendingRasterId=id;pendingRasterSource=source;pendingRasterSlot=slot;pendingRasterTheme=themeIdx;
  pendingRasterEpoch=mediaConnectionEpoch;pendingRasterCarry=rasterBuildingCarryOn;
  // The back map is now work-in-progress. Keep drawing the untouched front.
  rasterBackValid=false;
  rasterWorkBegin(pendingRasterWork,p,next,rasterBackBuf,rasterBuf,old,
                  pendingRasterKeep && rasterBuildingCarryOn && themeIdx==1);
  return true;
}
bool queueRasterWork(const uint8_t *p,uint32_t len,int id) { return queueRasterWorkImpl(p,len,id,0,-1); }
bool queueCachedRasterWork(const uint8_t *p,uint32_t len,int slot) { return queueRasterWorkImpl(p,len,256+slot,1,slot); }
void pollRasterWork() {
  if(!pendingRasterWork.active)return;
  Bulk &b=bulks[3];
  if(!bleConnected || !bleAuthed || pendingRasterEpoch!=mediaConnectionEpoch ||
     b.id!=pendingRasterId || b.buf!=pendingRasterWork.packet ||
     pendingRasterTheme!=themeIdx || pendingRasterCarry!=rasterBuildingCarryOn) {
    cancelPendingRaster();return;
  }
  const uint32_t started=micros();
  do {
    if(rasterWorkStep(pendingRasterWork)) {
      installDecodedRaster(pendingRasterWork.packet,pendingRasterWork.next,pendingRasterWork.old,pendingRasterKeep);
      b.done=true;
      if(pendingRasterSource==1) pendingCacheAck="K,6,"+String(pendingRasterSlot);
      else pendingAck="K,3,"+String(pendingRasterId);
      navDirty=true;
      rasterWorkCancel(pendingRasterWork);
      pendingRasterSource=0; pendingRasterSlot=-1;
      return;
    }
  } while((uint32_t)(micros()-started)<16000);
}
