import AppKit
import WebKit

final class JSONWebKitCheck: NSObject, WKScriptMessageHandler {
    var web: WKWebView!
    var copied:[String]=[]
    var finished=false
    func start() throws {
        let config=WKWebViewConfiguration();config.userContentController.add(self,name:"jsonBridge")
        web=WKWebView(frame:NSRect(x:0,y:0,width:1120,height:780),configuration:config)
        let html=try String(contentsOfFile:"Sources/MarkNote/Resources/json-tool.html")
        web.loadHTMLString(html,baseURL:nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+35){if !self.finished{self.finish(false,"timed out")}}
    }
    func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage){
        guard let body=message.body as? [String:Any],let type=body["type"] as? String else{return}
        if type=="copy",let value=body["value"] as? String{copied.append(value)}
        guard type=="ready" else{return}
        web.evaluateJavaScript(#"""
        function check(value,message){if(!value)throw new Error(message);}
        check(getComputedStyle(document.querySelector('.cm-placeholder')).color==='rgb(176, 176, 176)','placeholder is too dark');
        check(document.querySelector('#tree .empty-icon svg'),'empty preview icon missing');
        const tabRect=document.querySelector('#tree-tab').getBoundingClientRect(),searchRect=document.querySelector('#tree-search').getBoundingClientRect();
        check(Math.abs(tabRect.height-searchRect.height)<1&&Math.abs(tabRect.top-searchRect.top)<1,'tabs/search alignment failed');
        const emptyTree=document.querySelector('#tree').getBoundingClientRect(),emptyCard=document.querySelector('.empty').getBoundingClientRect();
        check(Math.abs((emptyCard.top+emptyCard.bottom)/2-(emptyTree.top+emptyTree.bottom)/2)<3,'empty state not centered');
        check(getComputedStyle(document.querySelector('#splitter')).backgroundColor==='rgba(0, 0, 0, 0)','divider is not visually quiet');
        document.querySelector('#indent-menu').click();
        check(document.querySelector('.popover[role=listbox]'),'indent popover missing');
        document.querySelectorAll('.popover [role=option]')[1].click();
        check(document.querySelector('#indent').value==='4'&&!document.querySelector('.popover'),'popover selection failed');
        document.querySelector('#indent-menu').click();
        document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
        check(!document.querySelector('.popover')&&document.activeElement.id==='indent-menu','popover Escape focus failed');
        document.querySelector('#indent-menu').click();document.querySelectorAll('.popover [role=option]')[0].click();
        function checkSearchSpacing(){
          const field=document.querySelector('#tree-search'),count=document.querySelector('#search-count');
          count.textContent='1 / 206';field.focus();
          const a=field.getBoundingClientRect(),b=count.getBoundingClientRect(),c=document.querySelector('#search-prev').getBoundingClientRect();
          check(b.left-a.right>=7.5&&c.left-b.right>=7.5,'search count overlaps focused field or navigation');
          check(getComputedStyle(field).outlineStyle==='none','search focus ring extends outside field');
          check(count.scrollWidth<=count.clientWidth+1,'match count clipped');
        }
        checkSearchSpacing();
        var sample='{"z":900719925474099312345,"active":true,"profile":{"name":"你好","roles":["dev","admin"]},"items":[{"id":1},{"id":2,"optional":false}]}';
        window.configureJSON(sample,'example.json');
        check(window.jsonTool.analysis.valid,'initial JSON invalid');
        check(document.querySelectorAll('#input-editor .cm-line span').length>0,'syntax highlighting missing');
        check(document.querySelector('#tree details').open,'tree not expanded');
        document.querySelector('#tree .tree-children .tree-key').click();
        document.querySelector('[data-action=format]').click();
        check(window.jsonTool.input.state.doc.toString().includes('\n  "z"'),'format not applied');
        document.querySelector('#indent').value='4';document.querySelector('[data-action=format]').click();
        check(window.jsonTool.input.state.doc.toString().includes('\n    "z"'),'4-space indent missing');
        document.querySelector('[data-action=minify]').click();
        check(window.jsonTool.input.state.doc.toString()===sample,'minify changed number or data');
        document.querySelector('[data-action=escape]').click();document.querySelector('[data-action=unescape]').click();
        check(window.jsonTool.input.state.doc.toString()===sample,'escape round-trip failed');
        window.configureJSON(['{',' \"a\": 1',' \"b\": 2','}'].join('\n'),'broken.json');
        check(!window.jsonTool.analysis.valid,'missing comma accepted');
        check(document.querySelector('#validation').textContent.includes('第 3 行'),'error line missing');
        check(!!document.querySelector('.cm-lintRange-error'),'error underline missing');
        document.querySelector('#validation').click();
        check(window.jsonTool.input.state.doc.lineAt(window.jsonTool.input.state.selection.main.from).number===3,'error navigation failed');
        window.configureJSON(sample,'example.json');window.jsonTool.setMode('convert');
        for(const kind of ['yaml','xml','typescript','java']){
          document.querySelector('#conversion').value=kind;document.querySelector('#conversion').dispatchEvent(new Event('change'));
          const text=window.jsonTool.outputText;
          check(text.length>20,'empty '+kind+' conversion');
          if(kind==='xml')check(!new DOMParser().parseFromString(text,'application/xml').querySelector('parsererror'),'invalid XML');
          if(kind==='typescript')check(text.includes('export interface Root')&&text.includes('optional?: boolean'),'bad TypeScript optional field');
          if(kind==='java')check(text.includes('public class Root')&&text.includes('BigInteger z'),'bad Java big integer');
        }
        window.configureJSON('['+Array.from({length:1000},(_,i)=>i).join(',')+']','large.json');window.jsonTool.setMode('tree');
        check(window.jsonTool.analysis.nodes===1001,'node count wrong');
        check(document.querySelectorAll('.tree-row').length<=101,'tree not paged');
        document.querySelector('.more-nodes').click();check(document.querySelectorAll('.tree-row').length===201,'tree next page failed');
        window.configureJSON(sample,'example.json');
        const split=document.querySelector('#splitter');
        split.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowLeft',bubbles:true}));
        check(Number(split.getAttribute('aria-valuenow'))<50,'split keyboard resize failed');
        split.dispatchEvent(new MouseEvent('dblclick',{bubbles:true}));
        check(split.getAttribute('aria-valuenow')==='50','split reset failed');
        document.querySelector('#focus-tree').click();
        check(getComputedStyle(document.querySelector('#input-pane')).display==='none','exclusive view failed');
        document.querySelector('#focus-tree').click();
        check(getComputedStyle(document.querySelector('#input-pane')).display!=='none','split restoration failed');
        const focus=[...document.querySelectorAll('#tree .tree-row')].find(row=>row.textContent.includes('profile')).querySelector('.tree-actions button:last-child');focus.click();
        check(document.querySelector('#tree-path').textContent.includes('profile'),'subtree breadcrumb failed');
        check(!document.querySelector('#tree').textContent.includes('900719925474099312345'),'subtree focus failed');
        document.querySelector('#tree-path button').click();
        check(document.querySelector('#tree').textContent.includes('900719925474099312345'),'return to root failed');
        document.querySelector('#collapse-tree').click();
        check(!document.querySelector('#tree details').open,'collapse all failed');
        document.querySelector('#tree-depth').value='3';document.querySelector('#tree-depth').dispatchEvent(new Event('change'));
        check([...document.querySelectorAll('#tree details')].every(node=>node.open),'depth expansion failed');
        window.configureJSON(JSON.stringify({items:Array.from({length:10000},(_,i)=>({id:i,name:i===9999?'needle':'item'}))}),'large.json');
        document.querySelector('#tree-search').value='needle';
        window.jsonTool.runSearch();
        window.jsonTool.operate('format');
        true
        """#){result,error in
            guard error==nil,result as? Bool == true else{self.finish(false,"JSON interaction: \(String(describing:error))");return}
            guard self.copied.contains("$[\"z\"]") else{self.finish(false,"tree path copy bridge failed: \(self.copied)");return}
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
            self.web.evaluateJavaScript("({found:document.querySelector('#search-count').textContent==='1 / 1',current:document.querySelector('.search-current')?.textContent.includes('needle'),bounded:document.querySelectorAll('.tree-row').length<2000,status:document.querySelector('#search-count').textContent})"){result,error in
                guard error==nil,let result=result as? [String:Any],["found","current","bounded"].allSatisfy({result[$0] as? Bool == true}) else{self.finish(false,"large tree search: \(String(describing:result)) \(String(describing:error))");return}
                self.web.evaluateJavaScript("document.querySelector('#tree-search').value='';window.configureJSON(sample,'example.json');window.jsonTool.operate('format');"){_,_ in
            self.web.setFrameSize(NSSize(width:540,height:780))
            self.web.evaluateJavaScript(#"""
            checkSearchSpacing();var style=getComputedStyle(document.querySelector('#workspace'));
            ({stacked:style.gridTemplateColumns.split(' ').length===1,noOverflow:document.documentElement.scrollWidth<=innerWidth+1,retained:window.jsonTool.input.state.doc.toString().includes('900719925474099312345')})
            """#){result,error in
                guard error==nil,let value=result as? [String:Any],["stacked","noOverflow","retained"].allSatisfy({value[$0] as? Bool == true}) else{self.finish(false,"responsive layout: \(String(describing:result)) \(String(describing:error))");return}
                self.web.setFrameSize(NSSize(width:1120,height:780))
                DispatchQueue.main.asyncAfter(deadline:.now()+0.2){self.finish(true,"JSON native WebKit: highlighted editing, format/minify/escape, precise lint and jump, tree path copy, focus, search, depth, split controls and paging, four conversions, responsive stacked layout, big number preservation")}
            }
                }
            }
            }
        }
    }
    func finish(_ success:Bool,_ message:String){
        guard !finished else{return};finished=true
        if success,CommandLine.arguments.count>1 {
            web.takeSnapshot(with:nil){image,error in
                if let tiff=image?.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff),let data=bitmap.representation(using:.png,properties:[:]){try? data.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))}
                self.web.evaluateJavaScript("window.configureJSON('','');document.querySelector('#toast').textContent='';") { _,_ in
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.15) {
                        self.web.takeSnapshot(with:nil){emptyImage,_ in
                            if let tiff=emptyImage?.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff),let data=bitmap.representation(using:.png,properties:[:]){try? data.write(to:URL(fileURLWithPath:CommandLine.arguments[1].replacingOccurrences(of:".png",with:"-empty.png")))}
                            print("PASS: \(message), popover selection/Escape, centered empty state and muted divider");exit(0)
                        }
                    }
                }
            }
        }else{print("\(success ? "PASS" : "FAIL"): \(message)");exit(success ? 0:1)}
    }
}
let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let check=JSONWebKitCheck()
do{try check.start();app.run()}catch{print("FAIL: \(error)");exit(1)}
