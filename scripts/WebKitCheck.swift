import AppKit
import WebKit

// Runs the actual bundled editor in macOS WebKit, without controlling a user's app.
final class WebKitCheck: NSObject, WKScriptMessageHandler, WKURLSchemeHandler {
    var web: WKWebView!
    var loadedImage = false
    var finished = false
    func start() throws {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "bridge")
        config.setURLSchemeHandler(self, forURLScheme: "marknote")
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800), configuration: config)
        let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Sources/MarkNote/Resources/editor.html"
        let html = try String(contentsOfFile: path, encoding: .utf8)
        web.loadHTMLString(html, baseURL: URL(string: "marknote://vault/nested/"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if !self.finished { self.finish(false, "WebKit timed out") } }
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["type"] as? String == "ready" else { return }
        web.evaluateJavaScript("""
        window.configure('# WebKit 验证\\n\\n```swift\\nlet x = 42\\n```\\n\\n| 列一 | 列二 |\\n| --- | --- |\\n| a | b |\\n\\n![test](../attachments/pixel.png)',true,0);
        ({heading:document.querySelector('h1')?.textContent,code:document.querySelector('pre code')?.textContent,cells:document.querySelectorAll('td').length,toolbar:!!document.querySelector('[data-command="image"]'),selects:document.querySelectorAll('select').length,highlight:!!document.querySelector('.hljs-keyword')})
        """) { result, error in
            if let error { self.finish(false, "JavaScript: \(error)"); return }
            guard let value = result as? [String: Any], value["heading"] as? String == "WebKit 验证", value["code"] as? String == "let x = 42", value["cells"] as? Int == 2, value["toolbar"] as? Bool == true, value["selects"] as? Int == 0, value["highlight"] as? Bool == true else { self.finish(false, "Unexpected render result: \(String(describing: result))"); return }
            self.checkCodeControls()
        }
    }
    func checkCodeControls() {
        web.evaluateJavaScript("""
        var before = window.marknote.getMarkdown();
        window.setCodeTheme('light'); document.querySelector('.code-theme').click();
        ({dark:getComputedStyle(document.querySelector('.code-block')).backgroundColor==='rgb(32, 37, 46)',visible:!document.querySelector('pre').hidden&&getComputedStyle(document.querySelector('.code-controls')).display!=='none',removed:!!document.querySelector('.code-collapse')&&!document.querySelector('.code-header-toggle'),unchanged:before===window.marknote.getMarkdown(),cleanTop:!!document.querySelector('#toolbar [data-command=code]'),radius:getComputedStyle(document.querySelector('.code-block')).borderRadius,font:getComputedStyle(document.querySelector('pre code')).fontSize,lineHeight:getComputedStyle(document.querySelector('pre code')).lineHeight,weight:getComputedStyle(document.querySelector('.hljs-keyword')).fontWeight,aligned:Math.abs((document.querySelector('.code-language').getBoundingClientRect().top+document.querySelector('.code-language').getBoundingClientRect().height/2)-(document.querySelector('.code-copy').getBoundingClientRect().top+document.querySelector('.code-copy').getBoundingClientRect().height/2))<1})
        """) { result, error in
            guard error == nil, let value = result as? [String: Any], ["dark", "visible", "removed", "unchanged", "cleanTop", "aligned"].allSatisfy({ value[$0] as? Bool == true }), value["radius"] as? String == "8px", value["font"] as? String == "14px", value["lineHeight"] as? String == "22.4px", value["weight"] as? String == "400" else { self.finish(false, "Code controls: \(String(describing: result))"); return }
            self.checkCodeFold()
        }
    }
    func checkCodeFold() {
        web.evaluateJavaScript("""
        var block=document.querySelector('.code-block'),fold=block.querySelector('.code-collapse');
        var original=window.marknote.getMarkdown(),expandedHeight=block.getBoundingClientRect().height;
        fold.click();
        var collapsed=block.querySelector('pre').hidden && getComputedStyle(block.querySelector('pre')).display==='none' && block.getBoundingClientRect().height<expandedHeight && fold.getAttribute('aria-expanded')==='false';
        var header=getComputedStyle(block.querySelector('.code-controls')).display!=='none';
        var unchanged=window.marknote.getMarkdown()===original;
        block.querySelector('.code-copy').click();
        fold.click();
        ({collapsed:collapsed,header:header,unchanged:unchanged,expanded:!block.querySelector('pre').hidden && fold.getAttribute('aria-expanded')==='true',code:block.querySelector('code').textContent})
        """) {result,error in
            guard error == nil,let value=result as? [String:Any],["collapsed","header","unchanged","expanded"].allSatisfy({value[$0] as? Bool == true}),value["code"] as? String == "let x = 42" else {self.finish(false,"Code folding: \(String(describing:result)) \(String(describing:error))");return}
            self.checkImage(attempt:0)
        }
    }
    func checkImage(attempt: Int) {
        web.evaluateJavaScript("document.querySelector('img')?.naturalWidth || 0") { result, error in
            if (result as? Int ?? 0) > 0 && self.loadedImage {
                self.web.evaluateJavaScript("window.command('table'); window.marknote.getMarkdown().includes('|') && !!document.querySelector('#selection-bubble') && !!document.querySelector('#block-rail') && !!document.querySelector('.code-copy svg')") { result, error in
                    guard error == nil && result as? Bool == true else { self.finish(false, "Table insertion failed"); return }
                    self.checkCanvasBoundary()
                }
            } else if attempt < 30 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.checkImage(attempt: attempt + 1) }
            } else { self.finish(false, "Relative image did not decode in WebKit") }
        }
    }
    func checkCanvasBoundary() {
        web.evaluateJavaScript("""
        window.configure('```java\\npublic class Demo {}\\n```',true,0);window.scrollTo(0,0);
        var codeRect=document.querySelector('.code-block').getBoundingClientRect();
        var clickX=codeRect.left+20,clickY=codeRect.top-12;
        var target=document.elementFromPoint(clickX,clickY)||document.querySelector('#editor');
        target.dispatchEvent(new MouseEvent('mousedown',{bubbles:true,cancelable:true,button:0,clientX:clickX,clientY:clickY}));
        window.marknote.editor.commands.insertContent('代码上方说明');
        ({paragraph:window.marknote.editor.state.doc.firstChild.type.name==='paragraph',text:window.marknote.editor.state.doc.firstChild.textContent,code:document.querySelector('pre code').textContent,normal:!window.marknote.editor.isActive('codeBlock')})
        """) { result, error in
            guard error == nil, let value=result as? [String:Any], value["paragraph"] as? Bool == true,
                  value["text"] as? String == "代码上方说明", value["code"] as? String == "public class Demo {}", value["normal"] as? Bool == true else {
                self.finish(false, "Canvas click above leading code: \(String(describing: result)) \(String(describing: error))");return
            }
            self.checkFenceInput()
        }
    }
    func checkFenceInput() {
        web.evaluateJavaScript("""
        window.configure('',true,0);
        for(const character of '```java'){
          const view=window.marknote.editor.view,{from,to}=view.state.selection;
          const handled=view.someProp('handleTextInput',handler=>handler(view,from,to,character));
          if(!handled)view.dispatch(view.state.tr.insertText(character));
        }
        window.marknote.editor.view.dom.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',keyCode:13,bubbles:true,cancelable:true}));
        window.marknote.editor.commands.insertContent('public class Demo {}');
        ({code:window.marknote.editor.isActive('codeBlock'),language:window.marknote.editor.getAttributes('codeBlock').language,text:document.querySelector('pre code')?.textContent,highlight:!!document.querySelector('.hljs-keyword')})
        """) { result,error in
            guard error == nil,let value=result as? [String:Any],value["code"] as? Bool == true,value["language"] as? String == "java",value["text"] as? String == "public class Demo {}",value["highlight"] as? Bool == true else {self.finish(false,"Fence Enter: \(String(describing:result)) \(String(describing:error))");return}
            self.checkCodeExit()
        }
    }
    func checkCodeExit() {
        web.evaluateJavaScript("""
        var exitResults=[];
        for(var body of ['', 'public class Demo {}']) {
          for(var key of ['ArrowUp','ArrowLeft','Backspace']) {
            window.configure('reset',true,0);
            window.configure('```java\\n'+body+'\\n```',true,0);
            window.marknote.editor.commands.setTextSelection(1);
            var original=JSON.stringify(window.marknote.editor.state.doc.firstChild.toJSON());
            window.marknote.editor.view.dom.dispatchEvent(new KeyboardEvent('keydown',{key:key,keyCode:({ArrowUp:38,ArrowLeft:37,Backspace:8})[key],bubbles:true,cancelable:true}));
            var exited=window.marknote.editor.isActive('paragraph');
            window.marknote.editor.commands.insertContent('代码上方的说明');
            exitResults.push(exited && window.marknote.editor.state.doc.firstChild.textContent==='代码上方的说明' && JSON.stringify(window.marknote.editor.state.doc.child(1).toJSON())===original);
          }
        }
        window.configure('reset',true,0);window.configure('```java\\nkeep()\\n```',true,0);
        document.querySelector('.code-insert-before').click();
        window.marknote.editor.commands.insertContent('鼠标插入的说明');
        exitResults.push(window.marknote.editor.state.doc.firstChild.textContent==='鼠标插入的说明' && document.querySelector('pre code').textContent==='keep()');
        exitResults.every(Boolean)
        """) {result,error in
            guard error == nil,result as? Bool == true else {self.finish(false,"Exit code block: \(String(describing:result)) \(String(describing:error))");return}
            self.checkToolbarFlow()
        }
    }
    func checkToolbarFlow() {
        web.evaluateJavaScript("""
        window.configure('',true,0);
        for(const character of '正在输入的文字'){
          const view=window.marknote.editor.view,{from,to}=view.state.selection;
          const handled=view.someProp('handleTextInput',handler=>handler(view,from,to,character));
          if(!handled)view.dispatch(view.state.tr.insertText(character));
        }
        window.marknote.editor.commands.setTextSelection(4);
        document.querySelector('#paragraph-menu').click();
        document.querySelector('[aria-label="插入内容"] [data-command=h1]').click();
        var headingOK=!!document.querySelector('h1') && window.marknote.editor.state.doc.firstChild.textContent==='正在输入的文字';
        document.querySelector('#toolbar [data-command=code]').click();
        var codeOK=document.querySelector('pre code')?.textContent==='正在输入的文字';
        document.querySelector('#paragraph-menu').click();
        document.querySelector('[aria-label="插入内容"] [data-command=paragraph]').click();
        var p=document.querySelector('.tiptap > p'),r=p.getBoundingClientRect();
        p.dispatchEvent(new MouseEvent('mousemove',{bubbles:true,clientX:r.left+10,clientY:r.top+10}));
        document.querySelector('#block-rail button').click();
        document.querySelector('[aria-label="插入内容"] [data-command=h2]').click();
        ({heading:headingOK,code:codeOK,left:window.marknote.editor.state.doc.firstChild.type.name==='heading' && window.marknote.editor.state.doc.firstChild.attrs.level===2 && window.marknote.editor.state.doc.firstChild.textContent==='正在输入的文字',blocks:window.marknote.editor.state.doc.childCount})
        """) {result,error in
            guard error == nil,let value=result as? [String:Any], ["heading","code","left"].allSatisfy({value[$0] as? Bool == true}),value["blocks"] as? Int == 2 else {self.finish(false,"Toolbar/left menu workflow: \(String(describing:result)) \(String(describing:error))");return}
            self.checkRail(widths: [360,520,1000],index:0)
        }
    }
    func checkRail(widths: [CGFloat], index: Int) {
        guard index < widths.count else {
            checkResponsiveLayout()
            return
        }
        web.setFrameSize(NSSize(width: widths[index], height: 800))
        web.evaluateJavaScript("""
        window.configure('# 标题1\\n\\n正文',true,0);
        window.scrollTo(0,0);
        var heading = document.querySelector('h1');
        var rect = heading.getBoundingClientRect();
        heading.dispatchEvent(new MouseEvent('mousemove',{bubbles:true,clientX:rect.left+10,clientY:rect.top+10}));
        var rail = document.querySelector('#block-rail');
        var railRect = rail.getBoundingClientRect();
        var column = document.querySelector('.tiptap').getBoundingClientRect();
        var lineHeight = parseFloat(getComputedStyle(heading).lineHeight);
        var centered = Math.abs((column.left+column.right)/2-innerWidth/2)<1 && column.width<=800;
        var aligned = Math.abs(railRect.top+railRect.height/2-(rect.top+lineHeight/2))<1;
        var visible = !rail.hidden;
        document.dispatchEvent(new KeyboardEvent('keydown',{key:'Shift',bubbles:true}));
        var hidesOnTyping = rail.hidden;
        ({visible:visible,left:railRect.left,right:railRect.right,textLeft:rect.left,centered:centered,aligned:aligned,hidesOnTyping:hidesOnTyping})
        """) { result, error in
            guard error == nil, let value = result as? [String: Any], value["visible"] as? Bool == true, value["centered"] as? Bool == true, value["aligned"] as? Bool == true, value["hidesOnTyping"] as? Bool == true,
                  let left = value["left"] as? Double, let right = value["right"] as? Double,
                  let textLeft = value["textLeft"] as? Double, left >= 8, right <= textLeft - 8 else {
                self.finish(false, "Rail overlap at width \(widths[index]): \(String(describing: result)), \(String(describing: error))")
                return
            }
            self.checkRail(widths: widths, index: index + 1)
        }
    }
    func checkResponsiveLayout() {
        web.setFrameSize(NSSize(width:1000,height:800))
        web.evaluateJavaScript("""
        window.configure('# 自适应布局\\n\\n'+('需要随可用宽度自动换行的正文。'.repeat(12))+'\\n\\n```java\\n'+('veryLongCodeLine'.repeat(40))+'\\n```',true,0);
        var responsiveBefore=window.marknote.getMarkdown();
        var wideWidth=document.querySelector('main').getBoundingClientRect().width;
        var wideParagraphHeight=window.marknote.editor.view.dom.querySelector('p').getBoundingClientRect().height;
        true
        """) {_,error in
            guard error == nil else {self.finish(false,"Responsive setup: \(String(describing:error))");return}
            self.web.setFrameSize(NSSize(width:360,height:800))
            self.web.evaluateJavaScript("""
            var narrow=document.querySelector('main').getBoundingClientRect();
            ({adapts:narrow.width<wideWidth&&narrow.width>=240,wraps:window.marknote.editor.view.dom.querySelector('p').getBoundingClientRect().height>wideParagraphHeight,noPageOverflow:document.documentElement.scrollWidth<=innerWidth+1,unchanged:window.marknote.getMarkdown()===responsiveBefore})
            """) {result,error in
                guard error == nil,let value=result as? [String:Any],["adapts","wraps","noPageOverflow","unchanged"].allSatisfy({value[$0] as? Bool == true}) else {self.finish(false,"Responsive layout: \(String(describing:result)) \(String(describing:error))");return}
                self.checkLongDocument()
            }
        }
    }
    func checkLongDocument() {
        web.setFrameSize(NSSize(width:1000,height:800))
        web.evaluateJavaScript("""
        var longText='# 完整文档\\n\\n<u>保留原文</u>\\n\\n'+Array.from({length:80},(_,i)=>'## 章节 '+i+'\\n\\n'+('正文内容用于验证长文档换行和滚动。'.repeat(8))).join('\\n\\n')+'\\n\\n末尾验证标记';
        window.configure(longText,true,0);
        var view=window.marknote.editor;
        var rendered=!window.marknote.sourceMode && view.isEditable && view.view.dom.querySelectorAll('h2').length===80 && view.state.doc.lastChild.textContent==='末尾验证标记';
        view.commands.focus('end');view.commands.insertContent(' 可视化编辑验证');
        var savedRich=view.getMarkdown();
        rendered=rendered&&savedRich.includes('<u>保留原文</u>')&&savedRich.includes('末尾验证标记 可视化编辑验证');
        window.command('source');
        var source=document.querySelector('#source');
        ({rendered:rendered,full:source.value===savedRich,expanded:source.clientHeight>=source.scrollHeight-2,height:source.clientHeight})
        """) {result,error in
            guard error == nil,let value=result as? [String:Any], ["rendered","full","expanded"].allSatisfy({value[$0] as? Bool == true}),(value["height"] as? Double ?? 0)>2000 else {self.finish(false,"Long document: \(String(describing:result)) \(String(describing:error))");return}
            self.web.setFrameSize(NSSize(width:520,height:800))
            self.web.evaluateJavaScript("""
            window.dispatchEvent(new Event('resize'));
            var source=document.querySelector('#source');
            var expanded=source.clientHeight>=source.scrollHeight-2;
            window.command('source');
            window.scrollTo(0,document.documentElement.scrollHeight);
            var last=window.marknote.editor.view.dom.lastElementChild.getBoundingClientRect();
            ({expanded:expanded,unchanged:window.marknote.getMarkdown()===savedRich,bottomVisible:last.top>=0&&last.bottom<=innerHeight+2})
            """) {result,error in
                guard error == nil,let value=result as? [String:Any],["expanded","unchanged","bottomVisible"].allSatisfy({value[$0] as? Bool == true}) else {self.finish(false,"Long document resize/scroll: \(String(describing:result)) \(String(describing:error))");return}
                self.finish(true,"Native WebKit: HTML document opens directly in rich editing, 80 sections editable, typed text and HTML survive serialization, manual source mode fully scrollable, narrow-window final paragraph reachable; regression checks passed")
            }
        }
    }
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.path == "/attachments/pixel.png" else { urlSchemeTask.didFailWithError(CocoaError(.fileReadNoSuchFile)); return }
        loadedImage = true
        let data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aD1sAAAAASUVORK5CYII=")!
        urlSchemeTask.didReceive(URLResponse(url: url, mimeType: "image/png", expectedContentLength: data.count, textEncodingName: nil))
        urlSchemeTask.didReceive(data); urlSchemeTask.didFinish()
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    func finish(_ success: Bool, _ message: String) {
        guard !finished else { return }
        finished = true
        if success && CommandLine.arguments.count > 2 {
            let path = CommandLine.arguments[2]
            web.takeSnapshot(with: nil) { image, error in
                if let image, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) {
                    do { try png.write(to: URL(fileURLWithPath: path)); print("Snapshot: \(path)") }
                    catch { print("Snapshot error: \(error)") }
                }
                print("PASS: \(message)"); fflush(stdout); exit(0)
            }
            return
        }
        print("\(success ? "PASS" : "FAIL"): \(message)")
        fflush(stdout)
        exit(success ? 0 : 1)
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let check = WebKitCheck()
do { try check.start(); app.run() }
catch { print("FAIL: \(error)"); exit(1) }
