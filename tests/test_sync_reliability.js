// Exercise the actual Lua transmitter and producer, not a reimplementation.
const {createLuaEnv}=require('./test_sync_network_load');
const fs=require('fs'), path=require('path');
const {lua,lauxlib,to_luastring}=require('fengari');
function run(L,code){if(lauxlib.luaL_dostring(L,to_luastring(code))!==lua.LUA_OK)throw Error(lua.lua_tojsstring(L,-1));}
function env(){
 const L=createLuaEnv(`
 clock=1000;function GetTime() return clock end
 tickers={};scheduled={};attempts={};rejectType=nil;rejectCount=0;alwaysReject=false
 C_Timer.NewTicker=function(interval,fn) tickers[interval]=fn;return {Cancel=function() end} end
 C_Timer.After=function(delay,fn) scheduled[#scheduled+1]={at=clock+delay,fn=fn} end
 C_Timer.NewTimer=function(delay,fn) return {Cancel=function() end} end
 C_ChatInfo.SendAddonMessage=function(prefix,payload,channel)
  local kind=payload:match('^([^;]+)');local result=0
  if alwaysReject or (kind==rejectType and rejectCount>0) then result=3;rejectCount=rejectCount-1 end
  attempts[#attempts+1]={prefix=prefix,payload=payload,channel=channel,result=result,at=clock}
  return result
 end
 hooksecurefunc=function(t,k,fn)
  local original=t[k]
  t[k]=function(...) local result=original(...);fn(...);return result end
 end
 `);
 for(const file of ['Config.lua','Sync.lua'])run(L,fs.readFileSync(path.join(__dirname,'../MarketSync',file),'utf8'));
 run(L,`
 MarketSync.myRealm='Faerlina'
 local db={PersonalData={},GuildData={},NeutralData={},NeutralSwarmTSF=1000}
 for i=1,80 do db.NeutralData[tostring(i)]={vd=100,vm=i*100,vq=2} end
 MarketSync.GetRealmDB=function() return db end
 MarketSync.GetMyLatestNeutralScanDay=function() return 100 end
 MarketSync.GetAddOnMetadata=function() return '0.9.7-rc6' end
 MarketSync.IsLocalSyncIdentity=function(name) return name=='LocalPlayer' end
 MarketSync.GetLocalSyncIdentity=function() return 'LocalPlayer' end
 MarketSync.CanSync=function() return true end
 function Start() assert(MarketSync.StartDirectedBroadcast('N',0,100,1000,'LocalPlayer','Peer',2)) end
 function Tick(n,step)
  for _=1,n do clock=clock+(step or .35);tickers[.35]() end
 end
 function Accepted(kind)
  local out={};for _,a in ipairs(attempts) do if a.result==0 and a.payload:match('^([^;]+)')==kind then out[#out+1]=a.payload end end;return out
 end
 `);return L;
}
for(const kind of ['BEGIN','DATA','END']){
 const L=env();run(L,`
 rejectType='${kind}';rejectCount=2;Start();Tick(300)
 local refused={};for _,a in ipairs(attempts) do if a.result~=0 then refused[#refused+1]=a end end
 assert(#refused==2 and refused[1].payload==refused[2].payload,'Retry must preserve exact frame')
 local found=false;for _,a in ipairs(attempts) do if a.result==0 and a.payload==refused[1].payload then found=true end end
 assert(found,'Refused frame eventually accepted')
 assert(refused[2].at-refused[1].at>=.7,'Backoff prevents per-tick retry spam')
 assert(#Accepted('BEGIN')==1 and #Accepted('END')==1,'BEGIN and END accepted once')
 local sequence=0
 for _,payload in ipairs(Accepted('DATA')) do
  local encoded=payload:match('^DATA;[^;]+;([^;]+);')
  local n=MarketSync.FromBase36(encoded);assert(n==sequence+1,'No skipped or duplicate accepted sequence');sequence=n
 end
 assert(MarketSync.TxCount==80,'Only accepted records counted')
 assert(not MarketSync.GetSyncTaskStatus().outbound and MarketSync.SyncSendStats.refused==2)
 `);
 console.log('PASS retained '+kind+' frame, backoff, accepted sequence and completion');
}
{
 const L=env();run(L,`
 alwaysReject=true;Start();Tick(140)
 assert(not MarketSync.GetSyncTaskStatus().outbound,'Permanent refusal must release sender lane')
 assert(#Accepted('END')==0 and MarketSync.TxCount==0,'Refused sends must not claim success')
 assert(MarketSync.SyncQueueStats.aborted==1)
 local begin=0;for _,a in ipairs(attempts) do if a.payload:match('^BEGIN;') then begin=begin+1 end end
 assert(begin==5,'Exactly five refused BEGIN attempts before the 20-second abort')
 `);console.log('PASS permanent refusal aborts without false completion');
}
{
 const L=env();run(L,`
 Start();Tick(1);assert(#Accepted('BEGIN')==1)
 clock=clock+40;Tick(1)
 assert(not MarketSync.GetSyncTaskStatus().outbound and #Accepted('DATA')==0,'Do not resume an expired receiver lease after a long client hitch')
 `);console.log('PASS expired receiver lease cannot be revived by late progress');
}
{
 const L=env();run(L,`
 MarketSync.OtherTxBytesRate=1000;MarketSync.OtherTxAPIRate=5
 Start();Tick(40)
 assert(#Accepted('DATA')==0,'Initially yields to external pressure')
 Tick(12);assert(#Accepted('DATA')==1,'Sparse fair probe allows progress')
 Tick(30);assert(#Accepted('DATA')==1,'No probe burst under continued pressure')
 Tick(20);assert(#Accepted('DATA')==2,'Progress can continue without ignoring pressure')
 local before=#Accepted('DATA');MarketSync.OtherTxAPIRate=45;Tick(400)
 assert(#Accepted('DATA')==before and not MarketSync.GetSyncTaskStatus().outbound,'API flood pauses and ultimately expires transfer')
 `);console.log('PASS sparse progress probes, API flood gate and bounded stall');
}
{
 const L=env();run(L,`
 rejectType='NPULL';rejectCount=1
 assert(MarketSync.ScheduleDirectedPull('N',100,'Peer',101,1001))
 while #scheduled>0 do
  table.sort(scheduled,function(a,b) return a.at<b.at end)
  local timer=table.remove(scheduled,1);clock=timer.at;timer.fn()
 end
 assert(#attempts==1 and attempts[1].result==3 and MarketSync.GetSyncTaskStatus().controlQueued==1)
 Tick(20)
 assert(#Accepted('NPULL')==1 and MarketSync.GetSyncTaskStatus().controlQueued==0,'Refused immediate pull retries without losing request')
 `);console.log('PASS immediate directed PULL refusal enters bounded retry queue');
}
{
 const L=env();run(L,`
 for i=1,100 do MarketSync.QueueSyncControl('ADV;'..i,'ADV'..i) end
 assert(MarketSync.GetSyncTaskStatus().controlQueued==64,'Control queue bounded')
 assert(MarketSync.SyncQueueStats.dropped==36)
 clock=clock+31;Tick(1)
 assert(MarketSync.GetSyncTaskStatus().controlQueued==0 and #attempts==0,'Stale controls expire before sending')
 rejectType='ADV';rejectCount=2
 MarketSync.QueueSyncControl('ADV;latest','ADV');Tick(30)
 assert(#Accepted('ADV')==1 and MarketSync.GetSyncTaskStatus().controlQueued==0,'Control frame retained through refusal')
 `);console.log('PASS control queue size, expiry and retry retention');
}
{
 const L=env();run(L,`
 C_ChatInfo.SendAddonMessage('OverlordF',string.rep('x',400),'WHISPER')
 C_ChatInfo.SendAddonMessage('Other',string.rep('y',200),'GUILD')
 MarketSync.SendAddonMessageChecked(MarketSync.PREFIX,'READY','GUILD')
 clock=clock+4;tickers[1]()
 assert(math.abs(MarketSync.OtherTxBytesRate-150)<.001,'Normalize actual elapsed time')
 assert(math.abs(MarketSync.OtherTxAPIRate-.5)<.001)
 assert(MarketSync.OtherTransportRates.WHISPER.rate==100 and MarketSync.OtherTransportRates.GUILD.rate==50)
 assert(MarketSync.SyncSendRates.accepted==.25,'Own result rates separate from attempts')
 alwaysReject=true;local ok=MarketSync.SendAddonMessageChecked(MarketSync.PREFIX,'X','GUILD');assert(not ok)
 clock=clock+2;tickers[1]()
 assert(MarketSync.SyncSendRates.refused==.5 and MarketSync.OtherTxBytesRate==0,'Refusal measured without misclassifying own load')
 alwaysReject=false
 C_ChatInfo.SendAddonMessage(MarketSync.DATA_PREFIXES[2],'LEGACY','GUILD')
 clock=clock+1;tickers[1]();assert(MarketSync.OtherTxBytesRate==0,'All own data prefixes excluded from external traffic')
 MarketSync.SendAddonMessage=function() return nil end;assert(MarketSync.SendAddonMessageChecked('MSync','X','GUILD'))
 MarketSync.SendAddonMessage=function() return true end;assert(MarketSync.SendAddonMessageChecked('MSync','X','GUILD'))
 MarketSync.SendAddonMessage=function() return false end;assert(not MarketSync.SendAddonMessageChecked('MSync','X','GUILD'))
 MarketSync.SendAddonMessage=function() error('send failure') end;assert(not MarketSync.SendAddonMessageChecked('MSync','X','GUILD'))
 assert(MarketSync.SyncSendStats.errors==1)
 `);console.log('PASS elapsed-time/transport accounting, own prefixes, API results and legacy compatibility');
}
{
 // Manual Broadcast sends MarketSync's own GuildData, so it must work on Forever
 // where there is no Auctionator database.
 const L=env();run(L,`
 Auctionator=nil
 local db=MarketSync.GetRealmDB()
 db.GuildData={}; db.PersonalData={}; db.LatestBucket=nil
 assert(MarketSync.BroadcastRecentData()==false,'nothing scanned yet: nothing to broadcast')
 db.GuildData['2835']={m=5,latestBucket=997776,vh={['20787']='0:5:5cg'}}
 db.LatestBucket=997776; db.SwarmTSF=1000
 assert(MarketSync.BroadcastRecentData(),'Broadcast works without Auctionator')
 `);console.log('PASS manual broadcast does not require Auctionator');
}
{
 // Guild row counts are cached between advertisements and recounted after a change.
 const L=env();run(L,`
 local db=MarketSync.GetRealmDB()
 db.GuildData={a={latestBucket=10},b={latestBucket=20},c={latestBucket=30}}
 local walks=0
 local realPairs=pairs
 pairs=function(t) if t==db.GuildData then walks=walks+1 end return realPairs(t) end
 assert(MarketSync.GetTotalGuildItemCount()==3 and MarketSync.CountRecentItemsBucket(20)==2)
 local first=walks
 for _=1,50 do MarketSync.GetTotalGuildItemCount();MarketSync.CountRecentItemsBucket(20) end
 assert(walks==first,'repeat advertisements reuse the cached counts, walked '..(walks-first)..' more times')
 db.GuildData.d={latestBucket=40};MarketSync.InvalidateSyncCounts()
 assert(MarketSync.GetTotalGuildItemCount()==4 and MarketSync.CountRecentItemsBucket(20)==3,'a change is recounted')
 db.PersonalData.e={m=5,latestBucket=50,observedAt=9}
 MarketSync.MergePersonalIntoGuild('e')
 assert(MarketSync.GetTotalGuildItemCount()==5,'merging a scan row invalidates the counts')
 clock=clock+61;db.GuildData.f={latestBucket=60}
 assert(MarketSync.GetTotalGuildItemCount()==6,'counts expire after a minute even without a signal')
 pairs=realPairs
 `);console.log('PASS guild row counts are cached and invalidated');
}
{
 // Scans live only in PersonalData. Sync still sends them, and the one-time
 // cleanup removes the copies older versions wrote into GuildData.
 const L=env();run(L,`
 local db=MarketSync.GetRealmDB()
 local day=MarketSync.GetCurrentScanDay()
 local bucket=day*48+5
 db.GuildData={}
 db.PersonalData={['777']={m=50,d=day,observedAt=900,latestBucket=bucket,h={[tostring(day)]='5:1e:2'},vh={[tostring(day)]='5:1e:2'}}}
 db.LatestBucket=bucket;db.SwarmTSF=1000
 assert(MarketSync.CountRecentItemsBucket(0)==1 and MarketSync.GetTotalGuildItemCount()==1,'your scan is advertised')
 assert(MarketSync.StartDirectedBroadcast('M',0,bucket,1000,'LocalPlayer','Peer'))
 Tick(200)
 assert(#Accepted('BEGIN')==1 and (#Accepted('DATA')+#Accepted('D3'))>=1 and #Accepted('END')==1,'your scan is sent without a guild copy')

 -- A guild row merged from both: your copied points go, guild members' points stay.
 db.GuildData={
  ['777']={source='Personal',m=50,latestBucket=bucket,h={[tostring(day)]='5:1e:2,9:2s:1'},vh={[tostring(day)]='5:1e:2'}},
  ['778']={source='Personal',m=60,h={[tostring(day)]='4:1o:1'},vh={[tostring(day)]='4:1o:1'}},
  ['900']={source='Peer',m=70,h={[tostring(day)]='3:1y:1'}},
 }
 db.PersonalData['778']={m=60,d=day,h={[tostring(day)]='4:1o:1'},vh={[tostring(day)]='4:1o:1'}}
 db.GuildCopyCleanup=nil
 local done=MarketSync.RemovePersonalCopiesFromGuild(db,1)
 assert(done==false,'cleanup works in steps')
 while not MarketSync.RemovePersonalCopiesFromGuild(db,1) do end
 assert(db.GuildData['777'].h[tostring(day)]=='9:2s:1','a guild member point stays, your copied point goes')
 assert(db.GuildData['777'].vh==nil,'copied sync history is removed')
 assert(db.GuildData['778']==nil,'a row that only held your copied scan is deleted')
 assert(db.GuildData['900'].h[tostring(day)]=='3:1y:1','rows from guild members are untouched')
 assert(db.PersonalData['778'].h[tostring(day)]=='4:1o:1','your own scan data is untouched')
 assert(MarketSync.RemovePersonalCopiesFromGuild(db)==true and db.GuildCopyCleanup==1,'runs once')
 `);console.log('PASS scans stored once are still sent, and old guild copies are cleaned up');
}
{
 // WHISPER traffic (e.g., OverlordF) must not starve MarketSync's GUILD budget
 // when total API rate is well below the client ceiling, while a revision-0 peer
 // in peerBaselineCensus must not widen an incremental pull to baseRevision 0.
 const L=env();run(L,`
 C_ChatInfo.SendAddonMessage('OverlordF',string.rep('x',800),'WHISPER')
 clock=clock+1;tickers[1]()
 assert(MarketSync.OtherTxBytesRate==800 and MarketSync.OtherWhisperTxBytesRate==800,'WHISPER bytes tracked separately')
 Start()
 Tick(10)
 assert(#Accepted('BEGIN')==1 and #Accepted('DATA')>=2,'GUILD transfer proceeds without yielding to WHISPER bytes')
 -- Reset and verify revision-0 census peer does not drag an incremental pull to 0
 Tick(400)
 local db=MarketSync.GetRealmDB()
 local day=MarketSync.GetCurrentScanDay()
 local oldBucket=(day-1)*48+1
 local reqBucket=day*48+2
 local newBucket=day*48+5
 db.GuildData={
  ['101']={m=10,latestBucket=oldBucket,vh={[tostring(day-1)]='1:a:1'}},
  ['102']={m=20,latestBucket=newBucket,vh={[tostring(day)]='5:k:1'}},
 }
 db.PersonalData={}
 db.LatestBucket=newBucket;db.SwarmTSF=2000
 MarketSync.NoteSyncPeerBaseline('M','FreshDataPackPeer',0)
 MarketSync.NoteSyncPeerBaseline('M','SlightlyBehindPeer',reqBucket-1)
 local beforeBegin=#Accepted('BEGIN')
 assert(MarketSync.StartDirectedBroadcast('M',reqBucket,newBucket,2000,'LocalPlayer','Requester'))
 Tick(200)
 local lastBegin=Accepted('BEGIN')[#Accepted('BEGIN')]
 assert(#Accepted('BEGIN')==beforeBegin+1 and lastBegin,'incremental broadcast started')
 local baseB36=lastBegin:match('^BEGIN;[^;]+;[^;]+;[^;]+;([^;]+);')
 assert(MarketSync.FromBase36(baseB36)==reqBucket-1,'revision-0 peer ignored; non-zero peer still widens delta, got '..tostring(MarketSync.FromBase36(baseB36)))
 `);console.log('PASS WHISPER decoupling and revision-0 baseline census guard');
}
