using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.Encodings.Web;
using System.Text.Json;
using LooppixMeter.Core;

try{
    if(args is ["draft",var tag,var notes,var x64,var arm64,var output]){
        var page=new Uri("https://github.com/simpleson-bot/looppix-meter/releases/tag/"+Uri.EscapeDataString(tag));
        UpdatePackage Package(string path,string arch){
            var file=new FileInfo(path);
            if(!file.Name.EndsWith("-windows-"+arch+"-Setup.exe",StringComparison.OrdinalIgnoreCase)||
               FileVersionInfo.GetVersionInfo(file.FullName).FileVersion!=$"{MeterVersion.Name}.{MeterVersion.Build}")
                throw new InvalidDataException();
            using var input=file.OpenRead();
            var url=new Uri(page.AbsoluteUri.Replace("/tag/","/download/")+"/"+Uri.EscapeDataString(file.Name));
            return new UpdatePackage(url,input.Length,Convert.ToHexString(SHA256.HashData(input)));
        }
        var draft=new UpdateRelease(1,"beta",MeterVersion.Name,MeterVersion.Build,DateTimeOffset.UtcNow,
            File.ReadAllText(notes),page,Package(x64,"x64"),Package(arm64,"arm64"));
        var options=new JsonSerializerOptions(UpdateManifest.Json){WriteIndented=true,Encoder=JavaScriptEncoder.UnsafeRelaxedJsonEscaping};
        Write(output,JsonSerializer.SerializeToUtf8Bytes(draft,options));
    }else if(args is ["draft-mac",var macTag,var macNotes,var version,var build,var macOutput]){
        Write(macOutput,MacManifest.Draft(macTag,File.ReadAllText(macNotes),version,MacManifest.BuildNumber(build)));
    }else if(args is ["sign",_,_,_,_] or ["sign-mac",_,_,_,_,_,_]){
        bool mac=args[0]=="sign-mac";
        string inputFile=args[1],id=args[2],privatePath=args[3],envelope=args[^1];
        // No keys in the repository, command line, error output or package directory.
        if(!UpdateManifest.Keys.TryGetValue(id,out var trusted)||string.IsNullOrWhiteSpace(trusted))
            throw new UpdateError("请先配置对应的客户端公钥。");
        var keyFile=new FileInfo(privatePath);
        if(mac&&keyFile.Attributes.HasFlag(FileAttributes.ReparsePoint))throw new UpdateError("私钥不能是链接。");
        for(var folder=keyFile.Directory;folder!=null;folder=folder.Parent)
            if(Path.Exists(Path.Combine(folder.FullName,".git"))||mac&&folder.Attributes.HasFlag(FileAttributes.ReparsePoint))
                throw new UpdateError("私钥必须保存在仓库外。");
        var payload=File.ReadAllBytes(inputFile);
        using var signer=ECDsa.Create();
        signer.ImportFromPem(File.ReadAllText(keyFile.FullName));
        var result=mac?MacManifest.Sign(payload,id,signer,UpdateManifest.Keys,args[4],MacManifest.BuildNumber(args[5]))
                      :UpdateManifest.Sign(payload,id,signer,UpdateManifest.Keys);
        Write(envelope,result);
    }else{
        Console.Error.WriteLine("draft <tag> <notes.txt> <x64.exe> <arm64.exe> <draft.json>\nsign <draft.json> primary|backup <external.pem> <update-v1.json>");
        Console.Error.WriteLine("draft-mac <tag> <notes.txt> <version> <build> <draft.json>\nsign-mac <draft.json> primary|backup <external.pem> <expected-version> <expected-build> <update-mac-v1.json>");
        return 2;
    }
    Console.WriteLine("已生成并完成检查。");return 0;
}catch(UpdateError e){Console.Error.WriteLine(e.Message);return 1;}
catch{Console.Error.WriteLine("处理失败，请检查文件、版本、密钥和输出路径。不会覆盖现有文件。");return 1;}

static void Write(string path,byte[] bytes){
    using var output=new FileStream(path,FileMode.CreateNew,FileAccess.Write);
    output.Write(bytes);
}
