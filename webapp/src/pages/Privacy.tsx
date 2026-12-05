import { Link } from 'react-router-dom'
import { ArrowLeft, FileText } from 'lucide-react'

/**
 * 隐私政策与免责条款（二级页面，首页底部进入）
 *
 * 文本口径：仿法律文件的书面表述，条款编号连续、互相引用有据。
 * 涉及金额与期限的表述，均取自后端实际生效的配置：
 *   定金可退期 7 天（含边界）、退款手续费 0
 *   次卡有效期 12 个月、到期作废
 *   人机验证票据 12 小时
 */
export default function Privacy() {
  return (
    <div className="page" style={{ maxWidth: 820 }}>
      <Link to="/" className="row fs13 mb16" style={{ gap: 6, color: 'var(--muted)' }}>
        <ArrowLeft size={14} /> 返回首页
      </Link>

      <h1 className="h1 serif row" style={{ gap: 8, alignItems: 'center' }}>
        <FileText size={22} color="#E0B060" /> 隐私政策与免责条款
      </h1>
      <p className="sub mb16">
        版本 v1.0　·　生效日期：2026 年 12 月 3 日　·　适用域名：huangyou.win
      </p>

      <div className="card card-pad mb16">
        <div className="h3">总则</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本文件由南阳尘光映画摄影工作室（以下简称“本店”）制定，适用于用户通过本站（huangyou.win，
          以下简称“本平台”）使用摄影棚预约、正片拍摄、场照拍摄、会员充值及相关服务（以下合称“服务”）的全过程。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本文件由两部分构成：<b>第一部分为隐私政策</b>，说明本店处理用户个人信息的范围、目的与方式；
          <b>第二部分为免责条款与服务规则</b>，约定服务成立、履行、变更、终止及责任分配。
          两部分共同构成完整条款，具有同等效力。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          用户提交预约、充值或使用本平台任何功能前，应当完整阅读并理解本文件全部内容。
          用户提交订单的行为，即表示其已阅读并同意受本文件约束；不同意的，请停止使用本平台。
          本文件与用户另行签署的书面协议不一致的，以书面协议为准。
        </p>
      </div>

      <div className="note mb16">
        <b>第一部分　隐私政策</b>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第一条　定义</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li><b>个人信息</b>：以电子或其他方式记录的与已识别或可识别的自然人有关的各种信息。</li>
          <li><b>用户</b>：通过本平台预约服务、购买会员卡或浏览本平台的任何自然人。</li>
          <li><b>取件码</b>：本平台为每个手机号生成的四位数字凭证，用于用户自助查询其预约、订单及会员信息。</li>
          <li><b>受托处理方</b>：受本店委托、按本店指示处理个人信息的第三方，包括但不限于人机验证服务提供者 Cloudflare, Inc.。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第二条　收集的个人信息范围</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本店仅收集实现服务目的所必需的个人信息，具体如下：
        </p>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li><b>身份与联系方式</b>：称呼（CN）、手机号码；正片与场照服务另需 QQ 号码，用于拍摄期间的沟通与素材传递。</li>
          <li><b>预约信息</b>：拍摄日期与时间、影棚或展会名称、拍摄主题或角色、张数、人数、服装与场景需求、备注。</li>
          <li><b>交易信息</b>：订单编号、金额、定金金额、支付渠道、收款确认状态、退款记录。</li>
          <li><b>会员信息</b>：会员身份标识、取件码散列值、次卡批次的剩余次数与有效期、次数消费流水。</li>
          <li><b>客户登记信息</b>：姓名、手机号码、沟通方式、备注。该项仅在用户于登记页明确勾选同意后收集。</li>
          <li><b>设备与访问信息</b>：登录会话标识、访问时间、IP 地址、浏览器标识（User-Agent）；用于身份校验、安全防护与操作审计。</li>
          <li><b>人机验证信息</b>：由 Cloudflare Turnstile 处理的验证信号，详见第四条第（三）项。</li>
        </ul>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本店不收集用户的身份证件号码、银行账户信息、支付密码、精确位置轨迹、通讯录、相册等内容。
          支付环节由用户与支付服务机构直接完成，本店不接触亦不存储用户的支付账户信息。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第三条　处理目的与合法性基础</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li><b>履行合同所必需</b>：确认档期、联系用户、交付拍摄成果、记录充值次数与消费流水。</li>
          <li><b>取得用户同意</b>：客户登记信息的收集、营销活动的推送。用户可随时撤回该同意，撤回不影响此前基于同意已完成的处理活动。</li>
          <li><b>履行法定义务</b>：依法保存交易记录、配合有权机关的调查取证。</li>
          <li><b>维护安全所必需</b>：识别与拦截恶意请求、防止重复下单与占用档期、留存操作审计日志。</li>
        </ul>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本店不将个人信息用于自动化决策、用户画像或与本平台服务无关的商业推广。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第四条　Cookie 及同类技术的使用</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （一）<b>会员会话 Cookie（member_sid）</b>：用户使用手机号与取件码登录会员中心后写入，
          有效期为 12 小时，用于在有效期内识别登录状态。关闭浏览器不会自动清除，用户可主动退出登录或清除浏览器数据。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （二）<b>进站验证票据（gate_pass）</b>：用户通过人机验证后写入，有效期为 12 小时，
          用于避免同一次访问期间重复验证。该票据由本店以密钥签名生成，不含用户身份信息；
          本店更换密钥或用户清除浏览器数据后即行失效。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （三）<b>人机验证（Cloudflare Turnstile）</b>：为防止脚本程序批量下单、恶意占用档期，
          本平台在用户进入首页时调用 Cloudflare, Inc. 提供的人机验证服务。该服务为此处理以下信号：
          客户端 IP 地址、TLS 指纹、User-Agent 请求头、站点标识（Sitekey）及来源域名。
          上述信号<b>仅用于区分自然人用户与自动化程序</b>，不用于识别、追踪或画像特定个人。
          在该处理活动中，本店为个人信息处理者，Cloudflare, Inc. 为受托处理方，按本店指示处理上述信号。
          Cloudflare, Inc. 就该服务作出的专门说明，见其发布的
          <a href="https://www.cloudflare.com/en-gb/turnstile-privacy-policy/"
            target="_blank" rel="noreferrer noopener" style={{ color: 'var(--gold)', margin: '0 4px' }}>
            Turnstile Privacy Addendum
          </a>
          （英文，构成其主隐私政策的补充）。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （四）本平台不使用第三方广告 Cookie、行为追踪脚本或社交插件。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第五条　委托处理、共享与对外提供</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li><b>委托处理</b>：本店委托 Cloudflare, Inc. 提供人机验证与网络加速服务；除实现该目的所必需的信号外，不向其提供用户个人信息。</li>
          <li><b>共享</b>：除本条第（三）项情形外，本店不向任何第三方共享用户个人信息。</li>
          <li><b>法定提供</b>：根据法律法规规定、司法或行政机关依法定程序提出的要求，本店可在必要范围内提供相应信息，并就提供情况在法律允许的范围内告知用户。</li>
          <li><b>禁止出售</b>：本店不出售、不出租用户个人信息，亦不将其用于与本次服务无关的用途。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第六条　存储地点与保存期限</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          用户个人信息存储于中华人民共和国境内的服务器。各类信息的保存期限如下：
        </p>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>预约与订单记录：自服务完成之日起保存 12 个月，用于对账、售后与争议处理。</li>
          <li>交易与退款记录：依法律法规关于交易记录保存的要求保存，不少于三年。</li>
          <li>会员次卡与次数流水：保存至该会员卡有效期届满后 12 个月。</li>
          <li>客户登记信息：保存 12 个月，逾期或用户要求删除时删除。</li>
          <li>登录会话标识：有效期 12 小时，到期自动失效。</li>
          <li>操作审计日志：保存 12 个月，仅用于内部账目核对与安全事件追溯。</li>
        </ul>
        <p className="fs13" style={{ lineHeight: 2 }}>
          保存期限届满或用户请求删除后，本店将删除或匿名化处理相应信息；
          法律法规另有规定或为处理未了结的争议所必需的，本店可在必要范围内继续保留。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第七条　用户的权利</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li><b>查阅与复制</b>：用户可通过手机号与取件码在“我的预约/订单”页面自助查阅其预约、订单与次数记录。</li>
          <li><b>更正与补充</b>：发现信息有误的，可联系本店更正；涉及手机号的变更，须到店核实身份后办理。</li>
          <li><b>删除</b>：用户可要求删除其个人信息。删除后取件码同时失效；法律法规要求保留的交易记录除外。</li>
          <li><b>撤回同意</b>：对基于同意收集的信息（如客户登记信息、营销推送），用户可随时撤回同意。</li>
          <li><b>注销</b>：用户可要求注销会员身份。注销后次卡剩余次数按第四条规定处理，已发生的交易不予恢复。</li>
        </ul>
        <p className="fs13" style={{ lineHeight: 2 }}>
          上述请求可通过本文件第十一条所列方式提出。本店将在核实用户身份后十五个工作日内答复并处理；
          对确实无法处理的请求，将说明理由。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第八条　未成年人保护</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本平台服务主要面向成年人。未满十四周岁的未成年人使用本平台，应当事先取得其父母或其他监护人的同意，
          并由监护人代为提交预约、完成付款。本店发现未经监护人同意收集了未成年人个人信息的，将及时删除相关信息。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第九条　安全措施与安全事件处置</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本店采取与业务规模相适应的技术与管理措施保护个人信息安全，包括：取件码仅以加盐散列值存储；
          管理员登录密码采用高强度散列算法存储并设置失败锁定；数据库部署于受限网络位置，仅对本机服务开放；
          后台操作留存审计日志。对上传的图片等静态资源，按访问路径进行隔离。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          发生或可能发生个人信息泄露、篡改、丢失的，本店将立即采取补救措施，
          并按法律规定向履行个人信息保护职责的部门及受影响的用户告知事件情况、可能的影响、已采取的措施及用户可采取的防范建议。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第十条　本政策的更新</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本店可因法律法规变化、业务调整或安全策略升级而修订本政策，修订后的文本将在本页面公布并更新版本号与生效日期。
          修订涉及用户权利实质减损的，本店将在页面显著位置提示，并在必要时重新取得用户同意。
          用户不同意修订内容的，可停止使用本平台；继续使用即视为接受修订后的政策。
        </p>
      </div>

      <div className="note mb16" style={{ marginTop: 28 }}>
        <b>第二部分　免责条款与服务规则</b>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第一条　服务主体与合同的成立</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （一）本平台由南阳尘光映画摄影工作室运营，提供影棚租用、正片拍摄、场照拍摄及会员次卡服务。
          服务的实际提供方为本店，本平台仅为接受预约与记录交易的工具。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （二）用户提交预约后，订单状态为“待确认”。<b>本店确认档期与付款方式后，双方之间的服务合同方为成立</b>；
          确认前订单对双方均不产生约束力，任何一方均可取消且不承担费用。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （三）档期以订单提交成功的时点为准，先提交者优先。因名额已满、时段冲突导致无法受理的，
          本店将拒绝该订单并说明理由。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第二条　预约的变更与取消</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>用户需变更档期的，应当尽早通知本店，由本店在可安排的时段内予以调整；调整是否收取费用，按第三条关于定金的规则处理。</li>
          <li>用户取消预约的，按第三条关于定金的规则处理。</li>
          <li>已经收款的订单，须先完成退款流程，方可变更为取消状态。此规则用于保证账目与订单状态一致，不构成对用户退款权利的限制。</li>
          <li>本店因自身原因无法提供服务的，应当提前通知用户，并全额退还已收款项或与用户协商改期。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第三条　定金与退款</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （一）定金用于担保用户按期到场，性质上属于履约定金，并非服务价款的全部。
          定金以外的尾款，按订单约定的方式于拍摄当日或本店指定的时点结清。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （二）退款规则如下：
        </p>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>用户在<b>拍摄日之前第七日（含第七日当日）</b>取消预约的，定金全额退还，本店不收取任何手续费。</li>
          <li>用户在拍摄日之前不足七日取消预约，或于约定时间未到场的，定金不予退还。该款项作为档期占用期间本店所失交易机会的补偿。</li>
          <li>因本店原因取消，或因第七条所述不可抗力导致无法履行的，定金全额退还。</li>
        </ul>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （三）退款的到账时间取决于支付服务机构与银行的处理进度，本店在确认退款后即行发起，
          不对第三方处理时长承担责任，但将协助用户查询与跟进。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第四条　会员次卡</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （一）会员次卡采用储值换算次数的形式发行：用户支付的金额按发行时公布的套餐全额换算为可用次数，
          单次折算单价于充值时锁定并记录于该批次，此后本店调整价格不影响已购批次的折算单价。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （二）次卡的有效期为自充值之日起<b>十二个月</b>。有效期届满未使用的次数失效，不予折现、不予补偿。
          本店于有效期届满前三十日通过站内提示方式告知用户，用户可在会员中心查阅各批次的有效期。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （三）次数的使用规则：
        </p>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>次数按档位消耗，一档为两小时，不足一档的按一档计算。</li>
          <li>下单使用次卡方式时，相应次数即被冻结；预约取消或未核销的，冻结次数予以释放。</li>
          <li>次数不设找零，不兑换现金，不计付利息。</li>
          <li>次卡与手机号绑定，<b>不支持线上转让</b>；确需转让的，应当到店办理并登记，由本店记录受让方信息。</li>
        </ul>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （四）已消费的次数视为服务已提供，不予退费。用户申请注销会员身份时，
          剩余次数按本条第二项的规定处理，本店不另行折现。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第五条　拍摄成果、交付与权利归属</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>成片数量、精修张数与交付时间，以订单确认的内容为准；订单未载明的，按本店公示的服务标准执行。</li>
          <li>拍摄成果的著作权归本店所有。本店授予用户基于个人非商业目的的使用权，
          包括自行保存、社交平台展示；未经本店书面许可，用户不得将成果用于商业用途或再许可他人使用。</li>
          <li><b>本店未经用户同意，不将用户肖像用于对外宣传、样片展示或任何商业用途</b>。
          本店拟将某次拍摄成果用作样片的，应当单独取得用户的书面同意；用户可随时撤回该同意，撤回后本店停止后续使用。</li>
          <li>本店按约定的保存期限保管原始素材；期限届满后，本店可删除原始文件，不另行通知。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第六条　用户的义务与保证</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>用户应当提供真实、准确、有效的联系方式。<b>因联系方式填写错误导致本店无法联系、取件码无法查询或凭证无法使用的，相应后果由用户承担</b>；本店将尽力协助查找，但不因此承担责任。</li>
          <li>用户应当保证其自带的服装、道具、角色设定及相关素材不侵犯第三方的著作权、商标权、肖像权或其他合法权益。
          因用户提供的素材引发争议的，由用户自行承担，并赔偿本店因此遭受的损失。</li>
          <li>用户应当遵守拍摄现场的秩序与安全要求，妥善保管随身财物。本店不对用户个人物品的遗失、损毁承担责任，但本店存在故意或重大过失的除外。</li>
          <li>用户不得利用本平台从事违法活动，不得批量提交虚假订单或以自动化程序占用档期。本店发现上述行为的，有权取消相关订单并拒绝提供服务。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第七条　不可抗力与情势变更</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          因自然灾害、恶劣天气、公共卫生事件、政府管制措施、场地被征用或损毁、摄影师突发疾病等
          不能预见、不能避免且不能克服的客观情况，致使服务无法按期履行的，
          <b>双方均不承担违约责任</b>。此种情形下，用户可选择无偿改期或要求全额退款；
          本店应当及时通知用户并提供必要的证明材料。障碍消除后，本店应优先为受影响用户安排档期。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第八条　第三方服务</div>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>进站人机验证由 Cloudflare, Inc. 提供，其对验证信号的处理见第一部分第四条第三项。</li>
          <li>支付由用户与微信支付、支付宝等支付服务机构之间直接完成，本店不接触用户的支付账户、密码及银行卡信息。</li>
          <li>因第三方服务中断、迟延或电信网络故障导致本平台暂时不可用的，本店不承担违约责任，
          但应当及时修复并协助用户完成已提交的订单。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第九条　责任限制</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （一）本店对因其违约或过错给用户造成的直接损失承担赔偿责任，
          <b>赔偿总额以该笔订单用户实际支付的金额为上限</b>。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （二）除法律强制性规定外，本店不对间接损失、可得利益损失、商誉损失及精神损害赔偿承担责任。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （三）因用户违反本文件约定、提供虚假信息或违反法律法规造成的损失，由用户自行承担。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （四）本条不排除或限制依法不得排除或限制的责任，包括因故意或重大过失造成人身损害的责任。
        </p>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第十条　条款变更、法律适用与争议解决</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （一）本店可对本文件进行修订，修订后的文本在本页面公布并更新版本号与生效日期。
          <b>已成立的订单，仍按该订单成立时生效的条款执行</b>。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （二）本文件的订立、效力、解释、履行及争议解决，适用中华人民共和国法律。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （三）因本文件产生的争议，双方应当首先友好协商；协商不成的，任何一方可向本店所在地有管辖权的人民法院提起诉讼。
        </p>
      </div>

      <div className="card card-pad">
        <div className="h3">第十一条　联系方式与投诉受理</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          运营主体：南阳尘光映画摄影工作室<br />
          联系电话：17319727263（微信同号）<br />
          受理事项：个人信息查阅、更正、删除、撤回同意、注销会员，以及对本文件的疑问与投诉。<br />
          响应时限：本店在核实身份后十五个工作日内答复。
        </p>
      </div>
    </div>
  )
}
