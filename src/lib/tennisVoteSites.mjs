// Candidate sites for the local preview. Live eligibility must be verified before activation.
export const VOTE_SITES = Object.freeze([
 {id:'vote4us',name:'Vote4Us',url:'https://browsergames.cc/vote/244?code=bg-enEJr8YW',role:'daily'},
 {id:'onlinesportmanagers',name:'OnlineSportManagers',url:'https://www.onlinesportmanagers.com/game-profile/tennis-239-tennis-legacy-rise-to-glory/',role:'optional'},
 {id:'webgamejp',name:'WebGameJp',url:'https://webgame.jp/en/games/4010',role:'daily'},
 {id:'browsergamestop',name:'BrowserGamesTop',url:'https://browsergamestop.com/vote/tennis-legacy-rise-to-glory',role:'daily'},
 {id:'webgamecharts',name:'Web Game Charts',url:'https://webgamecharts.com/vote/tennis-legacy-rise-to-glory',role:'disabled'},
 {id:'browsermmorpg',name:'BrowserMMORPG',url:'https://browsermmorpg.com/game-tennis-legacy-%e2%80%93-rise-to-glory--2039',role:'daily'},
 {id:'arena_top100',name:'Arena Top100',url:'https://www.arena-top100.com/index.php?a=in&u=bracko87',role:'daily'},
 {id:'browsergameradar',name:'Browser Game Radar',url:'https://www.browsergameradar.com/vote/tennis-legacy-rise-to-glory',role:'daily'}
].map(Object.freeze))
export const DAILY_PROVIDERS=Object.freeze(VOTE_SITES.filter(s=>s.role==='daily').map(s=>s.id))

// Arena and the first-party Radar receipt connection have explicit intent parameters.
// Other URLs are inert candidates until their respective adapters are configured.
export function providerVoteUrl(provider,token){
 if(typeof token!=='string'||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(token))return null;
 const site=VOTE_SITES.find(s=>s.id===provider&&s.role!=='disabled');if(!site)return null;
 const url=new URL(site.url);
 if(provider==='arena_top100')url.searchParams.set('id',token);
 if(provider==='browsergameradar')url.searchParams.set('tennis_intent',token);
 return url.toString();
}
