using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using LooppixMeter.Core;

static class MacUpdateChecks {
    internal static void Run(Dictionary<string,string> keys,ECDsa main,byte[] windows,Action<bool,string> check){
        void Reject(Action action,string title){
            try{action();check(false,title);}
            catch(Exception error)when(error is UpdateError or JsonException){check(true,title);}
        }
        var draft=MacManifest.Draft("mac-v1.2.3","模拟\n更新","1.2.3",42);
        byte[] Sign(byte[] bytes,string version="1.2.3",int build=42)=>
            MacManifest.Sign(bytes,"primary",main,keys,version,build);
        var mac=Sign(draft);
        check(MacManifest.Verify(mac,keys) is {Build:42,Version:"1.2.3",Notes:"模拟\n更新"},"Mac draft and sign");
        Reject(()=>UpdateManifest.Verify(mac,keys),"Windows rejects signed Mac release");
        Reject(()=>MacManifest.Verify(windows,keys),"Mac rejects signed Windows release");
        Reject(()=>Sign(draft,"1.2.4"),"Mac expected version");
        Reject(()=>Sign(draft,build:43),"Mac expected build");
        Reject(()=>MacManifest.Sign(draft,"backup",main,keys,"1.2.3",42),"Mac wrong private key");
        Reject(()=>Sign(MacManifest.Draft("tag",new string('a',50000),"1.2.3",42)),"Mac size after signing");
        foreach(string tag in new[]{"",".","..","a..b","a/b","a\\b","%2F","%252f","%2e%2e","abc?x","a#b","a\n"})
            Reject(()=>MacManifest.Draft(tag,"test","1.2.3",42),"Mac reject tag "+tag);
        foreach(string version in new[]{"1.2","1.2.3.4","1.2.x","1.+2.3"," 1.2.3"})
            Reject(()=>MacManifest.Draft("tag","test",version,42),"Mac invalid version "+version);
        foreach(string notes in new[]{""," \n","hi\u007f","a\0","a\u0085"})
            Reject(()=>MacManifest.Draft("tag",notes,"1.2.3",42),"Mac invalid notes");
        foreach(string build in new[]{"0","-1","+1","2147483648","1.0"})
            Reject(()=>MacManifest.BuildNumber(build),"Mac invalid build "+build);
        void Replace(string old,string replacement){
            var edited=Encoding.UTF8.GetString(draft).Replace(old,replacement);
            check(edited!=Encoding.UTF8.GetString(draft),"Mac mutation applied "+old);
            Reject(()=>Sign(Encoding.UTF8.GetBytes(edited)),"Mac invalid draft "+replacement);
        }
        Replace("\"schemaVersion\": 1","\"schemaVersion\": true");
        Replace("\"build\": 42","\"build\": 42.0");
        Replace("\"platform\": \"mac\",","");
        Replace("\"mac\"","\"windows\"");
        Replace("\"beta\"","\"stable\"");
        Replace("{","{\"other\": 1,");
        Replace("{","{\"\\u0062uild\":42,");
        Replace("\"publishedAt\": \"","\"publishedAt\": \"bad");
        foreach(string host in new[]{"github.com:443","github.com.evil","user@github.com","github.com:80"})
            Replace("github.com",host);

        using var fixture=JsonDocument.Parse(File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory,"update-mac-cases.json")));
        var testKeys=new Dictionary<string,string>{{"primary",fixture.RootElement.GetProperty("publicKey").GetString()!}};
        byte[] Case(string name)=>Encoding.UTF8.GetBytes(fixture.RootElement.GetProperty(name).GetRawText());
        check(MacManifest.Verify(Case("valid"),testKeys).Build==42,"fixed C# Mac fixture");
        check(UpdateManifest.Verify(Case("windows"),testKeys).Channel=="beta","fixed Windows fixture is signed");
        Reject(()=>UpdateManifest.Verify(Case("valid"),testKeys),"Windows rejects fixed Mac fixture");
        foreach(string name in new[]{"tampered","windows","wrongKey"})
            Reject(()=>MacManifest.Verify(Case(name),testKeys),"reject fixed Mac fixture "+name);
        Reject(()=>MacManifest.Verify(Case("valid"),UpdateManifest.Keys),"test key never trusted by production");
    }
}
