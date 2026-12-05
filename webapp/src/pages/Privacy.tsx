import { Link } from 'react-router-dom'
import { ArrowLeft, ShieldCheck } from 'lucide-react'

/**
 * 隐私政策 + 免责条款（二级页面，首页底部进入）
 *
 * 隐私部分按本系统实际收集的信息逐条写；
 * 免责条款按系统里真实生效的规则写（定金 7 天含边界、次卡 12 个月到期作废等），
 * 都取自后端配置，不写空话。
 */
export default function Privacy() {
  return (
    <div className="page" style={{ maxWidth: 760 }}>
      <Link to="/" className="row fs13 mb16" style={{ gap: 6, color: 'var(--muted)' }}>
        <ArrowLeft size={14} /> 返回首页
      </Link>

      <h1 className="h1 serif row" style={{ gap: 8, alignItems: 'center' }}>
        <ShieldCheck size={22} color="#E0B060" /> 隐私政策与免责条款
      </h1>
      <p className="sub mb16">
        最近更新：2026-12-03 · 适用于本站全部预约、会员充值与拍摄服务
      </p>

      <div className="note mb16">
        <b>第一部分 隐私政策</b> —— 我们收集什么、为什么收集、谁能看到、保存多久。
        人机验证（Cloudflare Turnstile）的说明见本节第四项。
      </div>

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

      <div className="note mb16" style={{ marginTop: 28 }}>
        <b>第二部分 免责条款</b> —— 与预约、付款、拍摄成果相关的责任约定。
        本部分与第一部分共同构成完整条款，下单即视为已阅读并同意。
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 一、服务提供方与预约的成立</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          本站由南阳尘光映画摄影工作室运营，提供影棚租用、正片拍摄、场照拍摄与会员次卡服务。
          你提交预约后，订单处于「待确认」状态，<b>需经店家确认档期与付款方式后服务关系才成立</b>；
          确认之前双方都可以取消，取消不产生费用。名额以提交成功的时刻为准，满员后无法再下单。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 二、定金与退款</div>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li>定金用于锁定档期，不是全款；尾款在拍摄当日结清或按订单约定支付</li>
          <li><b>拍摄日前 7 天（含第 7 天当天）取消，定金全额退还，不收手续费</b></li>
          <li>距拍摄日不足 7 天取消，或当日未到场，定金不予退还（作为档期占用补偿）</li>
          <li>因店家原因取消，定金全额退还，并可协助改期</li>
          <li>已收款的订单必须先走退款流程才能取消，避免账目与订单不一致</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 三、会员充值（次卡）</div>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li>充值金额全额换算为可用次数，单次单价按充值当时的套餐锁定，后续调价不影响已购次数</li>
          <li><b>次卡有效期 12 个月</b>（自充值日起算），到期未使用的次数作废，不能折现或转移给其他手机号</li>
          <li>次数不找零、不提现；如需转让，须到店办理登记</li>
          <li>已消费的次数视为服务已提供，不予退费</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 四、拍摄成果与素材使用</div>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li>成片数量、精修张数与交付时间以订单确认的内容为准</li>
          <li><b>未经你同意，不会把你的照片用于对外宣传</b>；如需作为样片展示，会单独征得你的同意</li>
          <li>你需要确保自带服装、道具、角色设定不侵犯第三方权利；因此产生的纠纷由你自行承担</li>
          <li>拍摄现场请自行保管贵重物品，店内不对个人物品遗失承担责任</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 五、档期变更与不可抗力</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          因恶劣天气、场地不可用、疫情或政府管制、摄影师突发疾病等不可抗力导致无法按约拍摄，
          双方可以<b>无偿改期</b>，或由你选择<b>全额退款</b>。此类情形不视为任何一方违约。
          非不可抗力的改期，请尽早告知，以便安排其他顾客。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 六、第三方服务</div>
        <ul className="fs13" style={{ lineHeight: 1.9, paddingLeft: 20 }}>
          <li>进站人机验证由 Cloudflare Turnstile 提供，其数据处理见第一部分第四项</li>
          <li>付款由你与微信 / 支付宝之间完成，本店不接触你的支付账户、银行卡与密码信息</li>
          <li>因第三方服务中断、延迟或运营商网络问题造成的不可用，不属于本店违约，但我们会协助核实与处理</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 七、信息真实性</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          请填写真实有效的手机号与联系方式。<b>因填写错误导致我们联系不上、取件码无法查询或凭证无法使用的，
          相应后果由填写方承担</b>；我们会尽力协助查找，但不承担因此产生的损失。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 八、责任范围</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          本店对因预约与拍摄服务直接造成的损失承担赔偿责任，
          <b>赔偿上限为该笔订单你实际支付的金额</b>。
          对间接损失、可得利益损失、精神损害赔偿等，除法律强制规定外不承担责任。
          因你违反本条款或提供虚假信息造成的损失，由你自行承担。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">免责 九、条款变更与争议解决</div>
        <p className="fs13" style={{ lineHeight: 1.9 }}>
          本条款如有变更，会在本页面更新并标注日期；<b>已成立的订单仍按下单时生效的条款执行</b>。
          发生争议先友好协商；协商不成的，适用中华人民共和国法律，
          由门店所在地有管辖权的人民法院处理。
        </p>
      </div>
    </div>
  )
}
