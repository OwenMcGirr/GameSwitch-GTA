const {execFileSync}=require('node:child_process')
const path=require('node:path')
execFileSync(path.join(process.env.WINDIR,'Microsoft.NET','Framework64','v4.0.30319','csc.exe'),
 ['/nologo','/platform:x64','/out:GtaInput.exe','GtaInput.cs'],{cwd:__dirname,stdio:'inherit',windowsHide:true})
