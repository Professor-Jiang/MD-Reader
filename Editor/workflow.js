import { Graph } from '@antv/x6';

export function renderWorkflow(container, text, save) {
  container.replaceChildren();
  let data;
  try { data = JSON.parse(text); } catch { container.textContent = '请填写有效的工作流 JSON'; return; }
  if (!Array.isArray(data.nodes)) { container.textContent = '工作流需要 nodes 数组'; return; }
  const bar = document.createElement('div'); bar.className = 'workflow-tools';
  const title = document.createElement('strong'); title.textContent = data.title || '工作流'; bar.append(title);
  const canvas = document.createElement('div'); canvas.className = 'workflow-canvas';
  const inspector = document.createElement('div'); inspector.className = 'workflow-inspector';
  container.append(bar, canvas, inspector);
  const graph = new Graph({container:canvas, autoResize:true, background:{color:'transparent'},
    panning:{enabled:true}, mousewheel:{enabled:true, modifiers:['ctrl','meta'], minScale:0.3,maxScale:2},
    connecting:{allowBlank:false, allowLoop:false, allowNode:false, allowEdge:false, snap:true, highlight:true,
      router:'manhattan', connector:'rounded', createEdge() { return this.createEdge({attrs:{line:{stroke:'#8295ad',strokeWidth:2,targetMarker:'block'}}}); }}
  });
  const ports = {groups: {
    in:{position:'left',attrs:{circle:{r:5,magnet:'passive',fill:'#fff',stroke:'#7293bb',strokeWidth:2}}},
    out:{position:'right',attrs:{circle:{r:5,magnet:true,fill:'#7293bb',stroke:'#fff',strokeWidth:1}}}
  },items:[{id:'in',group:'in'},{id:'out',group:'out'}]};
  const metadata = new Map();
  function addNode(n, x, y) {
    metadata.set(n.id,{...n});
    return graph.addNode({id:n.id,x,y,width:195,height:94,shape:'rect',ports,
      label:label(n), attrs:{body:{rx:10,ry:10,fill:'#edf3fa',stroke:'#7293bb',strokeWidth:1.5},
        label:{fill:'#263c58',fontSize:13,textWrap:{width:-20,height:-16,ellipsis:true}}}});
  }
  function label(n) { return String(n.title || n.id) + (n.description ? '\n' + String(n.description) : ''); }
  const edgeAttrs = {line:{stroke:'#8295ad',strokeWidth:2,targetMarker:'block'}};
  const valid = new Set();
  for (const [i,n] of data.nodes.entries()) {
    if (!n || typeof n.id !== 'string' || valid.has(n.id)) continue;
    valid.add(n.id); addNode(n,n.x ?? 24+(i%3)*235,n.y ?? 24+Math.floor(i/3)*128);
  }
  for (const e of Array.isArray(data.edges) ? data.edges : []) {
    if (valid.has(e.from) && valid.has(e.to)) graph.addEdge({source:{cell:e.from,port:'out'},target:{cell:e.to,port:'in'},router:'manhattan',connector:'rounded',attrs:edgeAttrs});
  }
  let selected, disposed = false, history = [], cursor = -1;
  function snapshot() {
    data.nodes = graph.getNodes().map(n => ({...metadata.get(n.id),id:n.id,...n.position()}));
    data.edges = graph.getEdges().map(e => ({from:e.getSourceCellId(),to:e.getTargetCellId()}));
    return JSON.stringify(data,null,2);
  }
  function persist() {
    const value = snapshot();
    if (history[cursor] !== value) { history = history.slice(0,cursor+1); history.push(value); cursor++; }
    updateTools();
    if (!disposed) save(value);
  }
  function restore(index) {
    if (index < 0 || index >= history.length) return;
    cursor=index; const value=history[cursor]; const state=JSON.parse(value);
    graph.clearCells(); metadata.clear();
    for (const n of state.nodes) addNode(n,n.x,n.y);
    for (const e of state.edges) graph.addEdge({source:{cell:e.from,port:'out'},target:{cell:e.to,port:'in'},router:'manhattan',connector:'rounded',attrs:edgeAttrs});
    select(null); updateTools(); save(value);
  }
  function button(parent, text, action) {
    const b = document.createElement('button'); b.type='button'; b.textContent=text; b.onclick=action; parent.append(b); return b;
  }
  function select(cell) {
    if (selected?.isNode()) selected.attr('body/stroke','#7293bb');
    selected = cell;
    if (cell?.isNode()) cell.attr('body/stroke','#5264d9');
    inspector.replaceChildren();
    if (!cell) { inspector.hidden=true; updateTools(); return; }
    inspector.hidden=false;
    if (cell.isNode()) {
      const info = metadata.get(cell.id) || {};
      for (const [key,placeholder] of [['title','节点名称'],['description','节点说明']]) {
        const input = document.createElement('input'); input.placeholder=placeholder; input.value=info[key] || '';
        input.setAttribute('aria-label',placeholder);
        input.oninput = () => { info[key]=input.value; metadata.set(cell.id,info); cell.setAttrs({label:{text:label(info)}}); persist(); };
        inspector.append(input);
      }
    } else { inspector.append(document.createTextNode('已选择连线')); }
    button(inspector,'删除',() => { graph.removeCell(cell); select(null); persist(); });
    updateTools();
  }
  button(bar,'＋ 添加节点',() => {
    const id = 'node-' + Date.now() + '-' + Math.random().toString(36).slice(2,7);
    const node = addNode({id,title:'新步骤'},40+graph.getNodes().length%4*24,40+graph.getNodes().length%4*24);
    select(node); persist();
  });
  button(bar,'适应画布',() => { if(graph.getNodes().length) graph.zoomToFit({padding:55,maxScale:1}); updateTools(); });
  const undo=button(bar,'↶',()=>restore(cursor-1)); undo.title='撤销';
  const redo=button(bar,'↷',()=>restore(cursor+1)); redo.title='重做';
  const zoom=button(bar,'100%',()=>{graph.zoomTo(1);updateTools();}); zoom.title='重置缩放';
  const del=button(bar,'删除',()=>{if(selected){graph.removeCell(selected);select(null);persist();}});
  function updateTools() {
    undo.disabled=cursor<=0; redo.disabled=cursor>=history.length-1;
    del.disabled=!selected; zoom.textContent=Math.round(graph.zoom()*100)+'%';
  }
  graph.on('scale',updateTools);
  graph.on('cell:click',({cell}) => select(cell));
  graph.on('blank:click',() => select(null));
  graph.on('node:moved',persist);
  graph.on('edge:connected',persist);
  history=[snapshot()]; cursor=0; select(null);
  return () => { disposed=true; graph.dispose(); };
}
