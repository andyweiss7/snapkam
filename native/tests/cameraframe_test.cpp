// Checks the camera conversion: colours, mirror, crop to fill, YUYV.
#include "cameraframe.h"
#include <QVideoFrameFormat>
#include <cstdio>
#include <vector>
static int fails=0;
#define CHECK(c,msg) do{ if(!(c)){ fails++; printf("FAIL %s\n",msg);} else printf("ok   %s\n",msg);}while(0)
int main(){
  const int W=1920,H=1080;
  // NV12: left half red-ish (Y=81,U=90,V=240 BT601 limited ~ red), right half pure gray Y=126 U=V=128
  std::vector<uchar> y(W*H), uv(W*H/2);
  for(int r=0;r<H;r++) for(int c=0;c<W;c++) y[r*W+c]= c<W/2?63:126;
  for(int r=0;r<H/2;r++) for(int c=0;c<W/2;c++){ uv[r*W+2*c]= c<W/4?102:128; uv[r*W+2*c+1]= c<W/4?240:128; }
  const uchar* planes[3]={y.data(),uv.data(),nullptr}; int strides[3]={W,W,0};
  QImage img=convertYuvFrame(QVideoFrameFormat::Format_NV12,{W,H},planes,strides,{1280,720},false,true,false);
  CHECK(img.size()==QSize(1280,720)&&img.format()==QImage::Format_RGBA8888,"size/format");
  QRgb L=img.pixel(100,300), R=img.pixel(1200,300);
  printf("   left %d %d %d  right %d %d %d\n",qRed(L),qGreen(L),qBlue(L),qRed(R),qGreen(R),qBlue(R));
  CHECK(qRed(L)>200 && qGreen(L)<60 && qBlue(L)<60,"red on the left");
  CHECK(abs(qRed(R)-128)<3 && abs(qGreen(R)-128)<3 && abs(qBlue(R)-128)<3,"gray on the right (709 limited, Y126->~128)");
  QImage m=convertYuvFrame(QVideoFrameFormat::Format_NV12,{W,H},planes,strides,{1280,720},true,true,false);
  CHECK(qRed(m.pixel(1200,300))>200 && abs(qRed(m.pixel(100,300))-128)<3,"mirror swaps sides");
  // YUYV, gray
  std::vector<uchar> yuyv(W*2*H); for(size_t i=0;i<yuyv.size();i+=4){yuyv[i]=235;yuyv[i+1]=128;yuyv[i+2]=235;yuyv[i+3]=128;}
  const uchar* p2[3]={yuyv.data(),nullptr,nullptr}; int s2[3]={W*2,0,0};
  QImage w=convertYuvFrame(QVideoFrameFormat::Format_YUYV,{W,H},p2,s2,{1280,720},false,true,false);
  CHECK(qRed(w.pixel(640,360))==255&&qGreen(w.pixel(640,360))==255,"YUYV white");
  // 4:3 source cropped to 16:9: top rows black-coded should be cut
  std::vector<uchar> y43(640*480,16), uv43(640*240,128);
  for(int r=60;r<420;r++) for(int c=0;c<640;c++) y43[r*640+c]=235;
  const uchar* p3[3]={y43.data(),uv43.data(),nullptr}; int s3[3]={640,640,0};
  QImage c=convertYuvFrame(QVideoFrameFormat::Format_NV12,{640,480},p3,s3,{1280,720},false,false,false);
  CHECK(qRed(c.pixel(640,2))>250 && qRed(c.pixel(640,717))>250,"4:3 cropped to fill 16:9");
  return fails;
}
