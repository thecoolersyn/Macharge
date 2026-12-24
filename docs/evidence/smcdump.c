#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <IOKit/IOKitLib.h>
// Minimal AppleSMC user-client parameter block definitions (80 bytes), self-contained.
typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVersion;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimitData;
typedef struct { uint32_t dataSize, dataType; uint8_t dataAttributes; } SMCKeyInfoData;
typedef struct {
  uint32_t key; SMCVersion vers; SMCPLimitData pLimitData; SMCKeyInfoData keyInfo;
  uint8_t result, status, data8; uint32_t data32; uint8_t bytes[32];
} SMCParamStruct;
static uint32_t code4(const char *s){uint32_t v=0;for(int i=0;i<4;i++)v=(v<<8)|(unsigned char)s[i];return v;}
static void key4(uint32_t v,char *s){s[0]=v>>24;s[1]=v>>16;s[2]=v>>8;s[3]=v;s[4]=0;}
static int call(io_connect_t c, SMCParamStruct *in, SMCParamStruct *out){
  size_t os=sizeof(*out); memset(out,0,sizeof(*out));
  kern_return_t kr=IOConnectCallStructMethod(c,2,in,sizeof(*in),out,&os);
  return (kr==KERN_SUCCESS && out->result==0);
}
static int info(io_connect_t c,uint32_t k,SMCKeyInfoData *ki){
  SMCParamStruct in,out; memset(&in,0,sizeof(in)); in.key=k; in.data8=9;
  if(!call(c,&in,&out)) return 0; *ki=out.keyInfo; return ki->dataSize>0;
}
static int readkey(io_connect_t c,uint32_t k,SMCKeyInfoData ki,SMCParamStruct *out){
  SMCParamStruct in; memset(&in,0,sizeof(in)); in.key=k; in.data8=5; in.keyInfo.dataSize=ki.dataSize;
  return call(c,&in,out);
}
int main(int argc,char**argv){
  io_service_t svc=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSMC"));
  if(!svc){printf("no service\n");return 1;}
  io_connect_t c=0; kern_return_t r=IOServiceOpen(svc,mach_task_self(),1,&c);
  if(r!=KERN_SUCCESS){printf("open 0x%x\n",r);return 1;}
  IOConnectCallMethod(c,0,nil,0,nil,0,nil,nil,nil,nil);
  SMCKeyInfoData ki; SMCParamStruct out;
  uint32_t kkey=code4("#KEY");
  if(!info(c,kkey,&ki) || !readkey(c,kkey,ki,&out)){printf("no #KEY\n");return 1;}
  uint32_t n=((uint32_t)out.bytes[0]<<24)|((uint32_t)out.bytes[1]<<16)|((uint32_t)out.bytes[2]<<8)|out.bytes[3];
  printf("#KEY=%u\n",n);
  const char *want = argc>1 ? argv[1] : "";
  int all = strcmp(want,"all")==0;
  for(uint32_t i=0;i<n;i++){
    SMCParamStruct q; memset(&q,0,sizeof(q)); q.data8=8; q.data32=i; SMCParamStruct ro;
    if(!call(c,&q,&ro)) continue;
    char name[5]; key4(ro.key,name);
    if(!all){
      int m = strncmp(name,"CH",2)==0 || strncmp(name,"bf",2)==0 || strncmp(name,"BF",2)==0 || strncmp(name,"B0",2)==0 || strncmp(name,"BC",2)==0 || strncmp(name,"PD",2)==0 || strncmp(name,"PS",2)==0 || strncmp(name,"AC-",3)==0 || strncmp(name,"VD",2)==0 || strncmp(name,"ID",2)==0 || strncmp(name,"TB0",3)==0 || strncmp(name,"PSTR",4)==0 || strncmp(name,"BUIC",4)==0;
      if(!m) continue;
    }
    SMCKeyInfoData ik; if(!info(c,ro.key,&ik)){ printf("%s size=? type=? attr=? <info failed>\n",name); continue; }
    char typ[5]; key4(ik.dataType,typ);
    if(readkey(c,ro.key,ik,&out)){
      printf("%s size=%u type=%s attr=0x%02x bytes=",name,ik.dataSize,typ,ik.dataAttributes);
      for(unsigned j=0;j<ik.dataSize && j<32;j++) printf("%02x",out.bytes[j]);
      printf("\n");
    } else {
      printf("%s size=%u type=%s attr=0x%02x <read failed>\n",name,ik.dataSize,typ,ik.dataAttributes);
    }
  }
  IOConnectCallMethod(c,1,nil,0,nil,0,nil,nil,nil,nil);
  IOServiceClose(c); IOObjectRelease(svc);
  return 0;
}
