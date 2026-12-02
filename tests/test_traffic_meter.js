// The once-per-second traffic meter in Sync.lua runs for the whole session.
// It must reuse its tables (fresh tables every second were the main cause of
// memory climbing between garbage collections) and still report correct rates.
const { createLuaEnv } = require('./test_sync_network_load');
const fs = require('fs'), path = require('path');
const { lua, lauxlib, to_luastring } = require('fengari');

function run(L, code) {
  if (lauxlib.luaL_dostring(L, to_luastring(code)) !== lua.LUA_OK) throw Error(lua.lua_tojsstring(L, -1));
}

const L = createLuaEnv(`
clock=1000;function GetTime() return clock end
tickers={}
C_Timer.NewTicker=function(interval,fn) tickers[interval]=fn;return {Cancel=function() end} end
C_Timer.After=function() end
C_Timer.NewTimer=function() return {Cancel=function() end} end
C_ChatInfo.SendAddonMessage=function() return 0 end
hooksecurefunc=function(t,k,fn)
 local original=t[k]
 t[k]=function(...) local result=original(...);fn(...);return result end
end
`);
for (const file of ['Config.lua', 'Sync.lua']) run(L, fs.readFileSync(path.join(__dirname, '../MarketSync', file), 'utf8'));

run(L, `
seen=nil
MarketSync.UpdateNetworkUI=function(_,_,_,_,rates) seen=rates end
function Second(sends)
  for _,s in ipairs(sends) do C_ChatInfo.SendAddonMessage(s[1],string.rep('x',s[2]),s[3]) end
  clock=clock+1
  tickers[1.0]()
end
Second({{'Questie',100,'GUILD'},{'D4',50,'RAID'},{'MSyncD1',200,'GUILD'}})
first={rates=seen,questie=nil,other=MarketSync.OtherTransportRates,send=MarketSync.SyncSendRates}
for _,row in ipairs(seen) do if row.prefix=='Questie' then first.questie=row end end
Second({{'Questie',40,'GUILD'},{'Questie',40,'GUILD'}})
`);

function check(name, expr) {
  run(L, `assert(${expr}, ${JSON.stringify(name)})`);
  console.log('PASS ' + name);
}

check('the addon list handed to the UI is the same table each second', 'seen==first.rates');
check('each addon keeps one reused row', "(function() for _,r in ipairs(seen) do if r.prefix=='Questie' then return r==first.questie end end end)()");
check('other-addon transport totals and own send rates are reused', 'MarketSync.OtherTransportRates==first.other and MarketSync.SyncSendRates==first.send');
check('rates come from this second only', "first.questie.rate==80 and first.questie.apiRate==2");
check('own prefixes are not counted as other traffic', "MarketSync.OtherTransportRates.GUILD.rate==80 and MarketSync.OtherTransportRates.RAID.rate==0");
check('an addon that went quiet still shows with a zero rate', "(function() for _,r in ipairs(seen) do if r.prefix=='D4' then return r.rate==0 end end end)()");
check('the list is sorted by bytes, highest first', 'seen[1].prefix==\'Questie\'');
check('the external byte rate excludes MarketSync', 'MarketSync.OtherTxBytesRate==80 and MarketSync.SyncTxBytesRate==0');
console.log('All 8 traffic meter tests passed.');
