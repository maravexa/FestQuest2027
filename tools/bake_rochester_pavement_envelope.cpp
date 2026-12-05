// Offline compiler for the game's projected asphalt triangles. All input is local.
// For each crossed terrain triangle, lower its three lattice vertices at most to
// the same road plane minus 6cm. The difference of affine functions cannot turn
// positive within their overlap. Triangles outside a road cell are never deleted.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <map>
#include <set>
#include <string>
#include <vector>
#include <stdexcept>
struct P {float x,y,z;};
struct X {double x,z;};
using K=std::pair<int,int>;
inline double side(X a,X b,X c){return (b.x-a.x)*(c.z-a.z)-(b.z-a.z)*(c.x-a.x);}
inline int tile(double v){return int(std::floor(v/256.));}
inline int fld(int x,int s){return int(std::floor(double(x)/s));}
inline int mod(int x,int s){return x-fld(x,s)*s;}
struct Grid { int n=0; std::vector<uint16_t> h; };
struct World {
 std::map<K,Grid> g;
 std::map<K,uint16_t> seam;
 int step(int x,int z){auto it=g.find({x,z}); return it==g.end()?0:256/it->second.n;}
 void cap(int x,int z,int y,Grid& v,int tx,int tz){
   int lx=x-tx*256,lz=z-tz*256;
   auto &a=v.h[(lz/(256/v.n))*(v.n+1)+lx/(256/v.n)];a=std::min<int>(a,y);
   if(lx==0||lz==0||lx==256||lz==256){
    auto p=seam.emplace(K{x,z},y);p.first->second=std::min<int>(p.first->second,y);
   }
 }
 void face(P a,P b,P c){
  double det=side({a.x,a.z},{b.x,b.z},{c.x,c.z});
  if(std::abs(det)<1e-6)return;
  const X t[3]={{a.x,a.z},{b.x,b.z},{c.x,c.z}};
  double gx=((b.y-a.y)*(c.z-a.z)-(c.y-a.y)*(b.z-a.z))/det;
  double gz=((b.x-a.x)*(c.y-a.y)-(c.x-a.x)*(b.y-a.y))/det;
  const double floor=std::min({a.y,b.y,c.y});bool vertical=(gx*gx+gz*gz>.35*.35);
  auto height=[&](int x,int z){return std::clamp(int(std::floor(100.*((vertical? floor:a.y+gx*(x-a.x)+gz*(z-a.z))-.06))),0,65534);};
  int minx=std::floor(std::min({a.x,b.x,c.x})),maxx=std::floor(std::max({a.x,b.x,c.x}));
  int minz=std::floor(std::min({a.z,b.z,c.z})),maxz=std::floor(std::max({a.z,b.z,c.z}));
  for(int tz=tile(minz);tz<=tile(maxz);++tz)for(int tx=tile(minx);tx<=tile(maxx);++tx){
   auto it=g.find({tx,tz});if(it==g.end())continue;
   Grid& v=it->second;int s=256/v.n;
   int ix0=std::max(0,fld(minx-tx*256,s)),iz0=std::max(0,fld(minz-tz*256,s));
   int ix1=std::min(v.n-1,fld(maxx-tx*256,s)),iz1=std::min(v.n-1,fld(maxz-tz*256,s));
   for(int iz=iz0;iz<=iz1;++iz)for(int ix=ix0;ix<=ix1;++ix){
    int x=tx*256+ix*s,z=tz*256+iz*s;
    for(int half=0;half<2;++half){
     std::array<K,3> u=half?std::array<K,3>{{{x+s,z+s},{x,z+s},{x+s,z}}}:std::array<K,3>{{{x,z},{x+s,z},{x,z+s}}};
     // Triangle against triangle separating axes. Accept touching (seams).
     bool miss=false;
     for(int k=0;k<3&&!miss;++k){
      X j=t[k],n=t[(k+1)%3]; double sg=det>0?1.:-1.;
      miss=true;for(auto p:u)if(sg*side(j,n,{double(p.first),double(p.second)})>=-1e-5)miss=false;
     }
     for(int k=0;k<3&&!miss;++k){auto j=u[k],n=u[(k+1)%3];miss=true;
      for(auto p:t)if(side({double(j.first),double(j.second)},{double(n.first),double(n.second)},p)>=-1e-5)miss=false;
     }
     if(miss)continue;
     for(auto p:u){
      auto [vx,vz]=p;cap(vx,vz,height(vx,vz),v,tx,tz);
      // Fine mesh boundary vertices are constrained to the adjoining coarser
      // edge in Godot. Constrain endpoints of that edge, not just the midpoint.
      if(vx==tx*256||vx==(tx+1)*256){
       int coarse=step(tx+(vx==tx*256?-1:1),tz);if(coarse>s&&mod(vz,coarse)){
        int low=fld(vz,coarse)*coarse; cap(vx,low,height(vx,low),v,tx,tz);cap(vx,low+coarse,height(vx,low+coarse),v,tx,tz);
       }
      }
      if(vz==tz*256||vz==(tz+1)*256){
       int coarse=step(tx,tz+(vz==tz*256?-1:1));if(coarse>s&&mod(vx,coarse)){
        int low=fld(vx,coarse)*coarse;cap(low,vz,height(low,vz),v,tx,tz);cap(low+coarse,vz,height(low+coarse,vz),v,tx,tz);
       }
      }
     }
    }
   }
  }
 }
};
static void u16(std::ostream& o,int v){o.put(char(v&255));o.put(char((v>>8)&255));}
int main(int ac,char** av){
 if(ac!=4){std::cerr<<"Usage: compiler meshes.bin grids.txt output-prefix\n";return 2;}
 for(int q=0;q<3;++q){
  World w;int tier,x,z,n;std::ifstream grids(av[2]);
  while(grids>>tier>>x>>z>>n)if(tier==q)w.g[{x,z}]={n,std::vector<uint16_t>((n+1)*(n+1),65535)};
  if(w.g.empty())return 2;
  std::ifstream f(av[1],std::ios::binary);std::array<P,3> t;int count=0;
  while(f.read(reinterpret_cast<char*>(t.data()),sizeof(t))){w.face(t[0],t[1],t[2]);++count;}
  if(count<1||f.gcount())return 3;
  std::ofstream o(std::string(av[3])+std::to_string(q)+".raw",std::ios::binary);o.write("FQCE",4);u16(o,1);u16(o,q);
  size_t nodes=0,tiles=0;
  for(auto& kv:w.g){auto [tx,tz]=kv.first;Grid& v=kv.second;int s=256/v.n;
   for(int i=0;i<=v.n;++i)for(K p:{K{0,i},K{v.n,i},K{i,0},K{i,v.n}}){
    auto it=w.seam.find({tx*256+p.first*s,tz*256+p.second*s});if(it!=w.seam.end()){auto& h=v.h[p.second*(v.n+1)+p.first];h=std::min(h,it->second);}
   }
   size_t valid=std::count_if(v.h.begin(),v.h.end(),[](int h){return h!=65535;});if(!valid)continue;
   u16(o,tx);u16(o,tz);u16(o,v.n);
   for(auto h:v.h)u16(o,h);
   nodes+=valid;++tiles;
  }
  std::cerr<<"tier="<<q<<" road_triangles="<<count<<" terrain_tiles="<<tiles<<" constrained_vertices="<<nodes<<"\n";
 }
}
