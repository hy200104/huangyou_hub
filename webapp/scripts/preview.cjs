const http = require('http'), fs = require('fs'), path = require('path')
const root = path.join(__dirname, '..', 'dist')
const types = { '.js': 'text/javascript', '.css': 'text/css', '.html': 'text/html' }
http.createServer((req, res) => {
  const p = req.url.split('?')[0]
  let file = path.join(root, p === '/' ? 'index.html' : p)
  if (!fs.existsSync(file)) file = path.join(root, 'index.html')
  res.writeHead(200, { 'content-type': types[path.extname(file)] || 'text/plain' })
  fs.createReadStream(file).pipe(res)
}).listen(4173, () => console.log('preview on 4173'))
