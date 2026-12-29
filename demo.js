(() => {
  const KEY = 'weftline_guest_demo_v1';
  const seed = {
    demands: [
      {id:'D-1001',title:'轻量女式针织开衫',category:'针织女装',quantity:600,price:8,currency:'EUR',days:45,specs:'棉混纺，柔软手感，适合秋季系列；支持小单试单及快速补单。'},
      {id:'D-1002',title:'印花中长连衣裙',category:'女装连衣裙',quantity:900,price:10.5,currency:'EUR',days:55,specs:'轻薄梭织面料，满幅印花，多个尺码；需要稳定复单能力。'}
    ],
    supplies: [
      {id:'S-2001',company:'演示供应商 A',title:'棉混纺针织开衫',category:'针织女装',moq:300,price:6.4,currency:'EUR',days:35,reorder:18,capacity:2200,specs:'棉混纺针织；支持小批量首单和同款快速补单。'},
      {id:'S-2002',company:'演示供应商 B',title:'女式针织上衣',category:'针织女装',moq:500,price:7.1,currency:'EUR',days:42,reorder:21,capacity:1800,specs:'针织上衣，可按买家尺码表调整；可提供样衣。'},
      {id:'S-2003',company:'演示供应商 C',title:'印花女式连衣裙',category:'女装连衣裙',moq:600,price:8.7,currency:'EUR',days:48,reorder:24,capacity:3000,specs:'轻薄梭织面料及数码印花；支持颜色和尺码组合。'}
    ], quotes: [], orders: []
  };
  const load = () => { try { const saved=JSON.parse(localStorage.getItem(KEY)); return saved&&saved.demands&&saved.supplies?saved:structuredClone(seed); } catch { return structuredClone(seed); } };
  let state=load(), role='buyer';
  const $=s=>document.querySelector(s), esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const persist=()=>localStorage.setItem(KEY,JSON.stringify(state));
  const toast=msg=>{const el=$('#toast');el.textContent=msg;el.classList.add('show');setTimeout(()=>el.classList.remove('show'),2100)};
  const categoryFit=(a,b)=>{const x=a.toLowerCase(),y=b.toLowerCase();return x===y||x.includes(y)||y.includes(x)||([...x].filter(c=>y.includes(c)).length>=2)};
  function render(){
    $('#workspaceTitle').textContent=role==='buyer'?'买家工作台':'供应商工作台';
    $('#buyerActions').classList.toggle('hidden',role!=='buyer');$('#supplierActions').classList.toggle('hidden',role!=='supplier');
    $('#demandList').innerHTML=state.demands.map(d=>`<article class="card"><h4>${esc(d.title)}</h4><p>${esc(d.specs)}</p><div class="meta"><span>${esc(d.category)}</span><span>${d.quantity} 件</span><span>目标 €${Number(d.price).toFixed(2)}</span><span>${d.days} 天</span></div><div class="card-actions"><button class="primary" data-analyze="${d.id}">查看匹配建议</button><span class="muted">${state.quotes.filter(q=>q.demandId===d.id).length} 份演示报价</span></div></article>`).join('');
    $('#supplierDemandList').innerHTML=state.demands.map(d=>`<article class="card"><h4>${esc(d.title)}</h4><p>${esc(d.specs)}</p><div class="meta"><span>${esc(d.category)}</span><span>${d.quantity} 件</span><span>目标 €${Number(d.price).toFixed(2)}</span></div><div class="card-actions"><button class="primary" data-quote="${d.id}">提交演示报价</button></div></article>`).join('');
    const quotes=state.quotes.map(q=>{const d=state.demands.find(x=>x.id===q.demandId);return d?`<article class="card"><h4>${esc(q.supplier)} · ${esc(d.title)}</h4><p>${q.quantity} 件 · MOQ ${q.moq} · ${q.days} 天生产 · ${q.reorder} 天补单</p><div class="meta"><span>€${Number(q.price).toFixed(2)} / 件</span><span>${esc(d.category)}</span></div><div class="card-actions"><button class="primary" data-order="${q.id}">买家发起交易请求</button></div></article>`:''}).join('');
    if(role==='buyer'&&quotes)$('#demandList').insertAdjacentHTML('beforeend',quotes);
    $('#orderList').innerHTML=state.orders.length?state.orders.map(o=>`<article class="order"><div><b>${esc(o.title)}</b><small>${esc(o.supplier)} · ${o.quantity} 件 · €${Number(o.price).toFixed(2)} / 件</small></div><span class="status">${esc(o.status)}</span><button class="quiet order-action" data-progress="${o.id}">推进演示节点</button></article>`).join(''):'<span class="muted">尚无交易请求。买家可从供应商报价发起演示交易。</span>';
  }
  function matches(demand){return state.supplies.map(s=>{let score=0,why=[];if(categoryFit(demand.category,s.category)){score+=30;why.push('品类接近')}else why.push('品类需确认');if(Number(demand.quantity)>=Number(s.moq)){score+=20;why.push('数量达到起订量')}else why.push('需求数量低于起订量');if(demand.currency===s.currency){if(Number(demand.price)>0&&Number(s.price)<=Number(demand.price)){score+=15;why.push('报价在买家目标价内')}else{score+=6;why.push('报价高于目标或目标价未填')}}else why.push('币种不一致，暂不可直接比价');if(Number(s.days)<=Number(demand.days)){score+=15;why.push('生产交期符合目标')}else why.push('生产交期可能偏长');if(Number(s.reorder)<=21){score+=15;why.push('补单速度适合快返')}else why.push('补单速度需确认');if(s.category&&s.moq&&s.price&&s.days&&s.reorder)score+=5;return{s,score,why}}).sort((a,b)=>b.score-a.score)}
  function analyze(id){const d=state.demands.find(x=>x.id===id)||state.demands[0];if(!d)return;const results=matches(d);$('#matchResults').innerHTML=`<div class="muted">匹配需求：${esc(d.title)} · 本地演示评分，不是实时 AI 结论；报价、样品和交付条件仍需双方核实。</div>`+results.map(({s,score,why})=>`<article class="match-card"><div class="match-head"><h4>${esc(s.company)} · ${esc(s.title)}</h4><span class="score">${score}/100</span></div><p>建议核对 ${esc(d.quantity)} 件需求与 ${esc(s.moq)} 件 MOQ、${s.days} 天生产交期和 ${s.reorder} 天补单周期。报价 ${s.currency} ${Number(s.price).toFixed(2)}，需确认价格口径、样品和交付条件。</p><div class="checks">${why.map(x=>`<span>${esc(x)}</span>`).join('')}</div></article>`).join('');}
  document.querySelectorAll('[data-role]').forEach(b=>b.addEventListener('click',()=>{role=b.dataset.role;document.querySelectorAll('[data-role]').forEach(x=>x.classList.toggle('active',x===b));render()}));
  $('#newDemand').addEventListener('click',()=>$('#demandDialog').showModal());
  $('#demandForm').addEventListener('submit',e=>{e.preventDefault();const f=new FormData(e.currentTarget);state.demands.unshift({id:`D-${Date.now()}`,title:f.get('title'),category:f.get('category'),quantity:Number(f.get('quantity')),price:Number(f.get('price')),currency:'EUR',days:Number(f.get('days')),specs:f.get('specs')});persist();e.currentTarget.reset();$('#demandDialog').close();render();toast('演示需求已保存在本机');});
  document.addEventListener('click',e=>{const close=e.target.closest('[data-close]');if(close)close.closest('dialog').close();const quote=e.target.closest('[data-quote]');if(quote){const d=state.demands.find(x=>x.id===quote.dataset.quote);const best=matches(d)[0]?.s;if(best&&!state.quotes.some(q=>q.demandId===d.id&&q.supplier===best.company)){state.quotes.push({id:`Q-${Date.now()}`,demandId:d.id,supplier:best.company,price:best.price,currency:best.currency,moq:best.moq,quantity:d.quantity,days:best.days,reorder:best.reorder});persist();render();toast('已提交一份演示报价')}else toast('当前需求已有该演示报价')}const order=e.target.closest('[data-order]');if(order){const q=state.quotes.find(x=>x.id===order.dataset.order);const d=state.demands.find(x=>x.id===q.demandId);state.orders.push({id:`O-${Date.now()}`,title:d.title,supplier:q.supplier,quantity:d.quantity,price:q.price,status:'待双方确认'});persist();render();toast('已创建本地演示交易请求')}const prog=e.target.closest('[data-progress]');if(prog){const o=state.orders.find(x=>x.id===prog.dataset.progress);const steps=['待双方确认','样品确认中','生产排期中','待发货'];o.status=steps[(steps.indexOf(o.status)+1)%steps.length];persist();render() }const a=e.target.closest('[data-analyze]');if(a)analyze(a.dataset.analyze)});
  $('#runMatch').addEventListener('click',()=>analyze(state.demands[0]?.id));
  $('#resetDemo').addEventListener('click',()=>{state=structuredClone(seed);persist();render();$('#matchResults').innerHTML='<span class="muted">演示已重置。运行分析后显示推荐结果和需确认事项。</span>';toast('演示数据已重置')});
  render();
})();

