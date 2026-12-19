
#if os(iOS)
import UIKit
import UniformTypeIdentifiers

// Import mode asks the Files provider to materialize an independent copy.
// Read synchronously in the delegate (before dismissing the picker), not after
// an escaping task when the temporary URL or security grant may be gone.
struct OneFileError:Error {
    let text:String
}
struct OneCopyPicker:UIViewControllerRepresentable {
    var multiple=false
    let deliver:(Result<[Data],OneFileError>)->Void
    func makeCoordinator()->Coordinator { Coordinator(deliver) }
    func makeUIViewController(context:Context)->UIDocumentPickerViewController {
        let picker=UIDocumentPickerViewController(forOpeningContentTypes:[.json,.text,.data],asCopy:true)
        picker.allowsMultipleSelection=multiple;picker.delegate=context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController:UIDocumentPickerViewController,context:Context) {}
    @MainActor final class Coordinator:NSObject,UIDocumentPickerDelegate {
        let deliver:(Result<[Data],OneFileError>)->Void
        private var done=false
        init(_ deliver:@escaping(Result<[Data],OneFileError>)->Void){self.deliver=deliver}
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){finish(.success([]))}
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]) {
            guard urls.count<=30 else {finish(.failure(.init(text:"最多选择 30 个文件")));return}
            var batch=[Data](),total=0
            for (i,url) in urls.enumerated(){
                let scoped=url.startAccessingSecurityScopedResource()
                defer { if scoped {url.stopAccessingSecurityScopedResource()} }
                do {
                    let h=try FileHandle(forReadingFrom:url);defer{try? h.close()}
                    let data=try h.read(upToCount:8_388_609) ?? Data()
                    guard !data.isEmpty else {finish(.failure(.init(text:"第 \(i+1) 个文件为空或尚未下载")));return}
                    total += data.count
                    guard data.count<=8_388_608,total<=16_777_216 else {finish(.failure(.init(text:"文件过大（单份限 8 MB，合计 16 MB）")));return}
                    batch.append(data.starts(with:[239,187,191]) ? Data(data.dropFirst(3)) : data)
                } catch {
                    let n=error as NSError
                    // No URLs, filenames, underlying error strings, or JSON bytes in diagnostics.
                    let domain=n.domain==NSCocoaErrorDomain ? "文件" : (n.domain==NSPOSIXErrorDomain ? "系统" : "读取")
                    finish(.failure(.init(text:"第 \(i+1) 个文件复制后仍无法读取（\(domain)错误 \(n.code)）。请在文件 App 中确认它已下载，或尝试粘贴 JSON。")));return
                }
            }
            finish(.success(batch))
        }
        private func finish(_ value:Result<[Data],OneFileError>){guard !done else{return};done=true;deliver(value)}
    }
}
#endif
