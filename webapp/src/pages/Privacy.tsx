import { Link } from 'react-router-dom'
import { ArrowLeft, ShieldCheck } from 'lucide-react'

/**
 * 隐私政策（二级页面，首页底部进入）
 * 内容按本系统实际收集的信息逐条写，不写空话。
 */
export default function Privacy() {
  return (
    <div className="page" style={{ maxWidth: 760 }}>
      <Link to="/" className="row fs13 mb16" style={{ gap: 6, color: 'var(--muted)' }}>
        <ArrowLeft size={14} /> 返回首页
      </Link>

      <h1 className="h1 serif row" style={{ gap: 8, alignItems: 'center' }}>
        <ShieldCheck size={22} color="#E0B060" /> 隐私政策
      </h1>
      <p className="sub mb16">最近更新：2026-12-03 · 适用于本站全部预约与会员服务</p>

      <div className="card card-pad mb16">
        <div className="h3">一、我们收集哪些信息</div>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li><b>预约影棚</b>：称呼（CN）、手机号、用途说明、拍摄人数、备注</li>
          <li><b>预约正片</b>：称呼、手机号、QQ、拍摄角色、场景、服装、拍摄日期与时段</li>
          <li><b>预约场照</b>：称呼、手机号、QQ、角色、张数、备注</li>
          <li><b>会员充值</b>：手机号、称呼、充值金额与次数、付款渠道</li>
          <li><b>客户登记</b>：姓名、手机号、沟通方式（需你主动勾选同意）</li>
          <li><b>技术信息</b>：登录会话 cookie、访问时的 IP 与浏览器标识（用于防刷与安全审计）</li>
          <li><b>人机验证</b>：进站时由 Cloudflare Turnstile 处理的少量信号，详见第四节</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">二、为什么要收集</div>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li>联系你确认档期、拍摄细节与付款</li>
          <li>生成本人的<b>取件码</b>，让你用手机号就能查到自己的预约与订单</li>
          <li>记录充值次数与消费流水，保证账目可核对</li>
          <li>防止重复下单、恶意占位与刷单</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">三、谁会看到</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          只有本店工作人员可以查看你的预约信息，且仅用于提供服务。
          <b>我们不会把你的手机号、QQ、照片出售或提供给任何第三方</b>；
          支付环节的收款码由你直接扫码付款，本站不接触你的支付账户与银行卡信息。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">四、人机验证（Cloudflare Turnstile）</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          为了防止脚本刷单、恶意占位，本站进站时使用 <b>Cloudflare Turnstile</b> 做一次人机验证。
          该服务由 Cloudflare, Inc. 提供，我们使用的是官方托管版本，验证结果只告诉我们「是人还是机器人」。
        </p>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          Cloudflare 为此会处理以下几项信号：
        </p>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li>你的 IP 地址</li>
          <li>浏览器 TLS 指纹（握手特征，不是你的文件或内容）</li>
          <li>User-Agent（浏览器名称与版本）</li>
          <li>本站的 Sitekey 与来源域名</li>
        </ul>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          这些信号<b>仅用于区分真人与机器人、拦截恶意流量</b>，不用于识别、画像或向你推送广告；
          Cloudflare 表示其无法据此直接识别到具体个人。在这个环节里，本店是数据的控制者，
          Cloudflare 作为受托方（数据处理者）按我们的指示处理。
        </p>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          验证通过后，本站会在你的浏览器写入一个 <code>gate_pass</code> cookie（12 小时有效），
          用来避免每次打开页面都重新验证；到期后会自动失效，你也可以随时清除浏览器数据来撤销它。
        </p>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          Cloudflare 关于该功能的专门说明见：
          <a href="https://www.cloudflare.com/en-gb/turnstile-privacy-policy/"
            target="_blank" rel="noreferrer noopener" style={{ color: 'var(--gold)' }}>
            Turnstile Privacy Addendum（英文）
          </a>
          ，其效力是对 Cloudflare 主隐私政策的补充。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">五、保存多久</div>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li>预约与订单记录：保存至服务完成后 12 个月，用于对账与售后</li>
          <li>充值与次数流水：随会员卡有效期保存，便于查询历史消费</li>
          <li>登录会话：12 小时自动失效</li>
          <li>操作审计日志：用于内部账目核对，不对外提供</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">六、你的权利</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          你可以随时联系门店要求<b>查询、更正或删除</b>你的个人信息。
          需要删除时，我们会同时作废你的取件码；为履行对账义务必需保留的交易记录除外。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">七、取件码说明</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          取件码是查询自己预约/订单的凭证，<b>一个手机号只有一个取件码</b>。
          请勿把取件码告诉他人；忘记可联系门店凭手机号核实后重发。
        </p>
      </div>

      <div className="card card-pad">
        <div className="h3">八、联系我们</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          门店：南阳尘光映画摄影工作室<br />
          电话：17319727263（同微信）<br />
          对本政策有疑问，随时联系上述方式。
        </p>
      </div>
    </div>
  )
}
