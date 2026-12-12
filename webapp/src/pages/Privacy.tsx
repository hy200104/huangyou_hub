import { Link } from 'react-router-dom'
import { ArrowLeft, FileText } from 'lucide-react'

/**
 * 隐私政策与免责条款（二级页面，首页底部进入）
 *
 * 本文件依据《中华人民共和国个人信息保护法》(PIPL)、《中华人民共和国民法典》、
 * 《中华人民共和国消费者权益保护法》及相关法律法规重新编写。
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
        版本 v1.2.0　·　生效日期：2026 年 12 月 13 日　·　适用域名：huangyou.win
      </p>

      <div className="card card-pad mb16">
        <div className="h3">总则</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          本文件由南阳尘光映画摄影工作室（以下简称“本店”或“我们”）制定，依据《中华人民共和国个人信息保护法》（以下简称《个人信息保护法》）、
          《中华人民共和国民法典》（以下简称《民法典》）及《中华人民共和国消费者权益保护法》等法律法规，
          规范用户通过本平台（huangyou.win，以下简称“本平台”）使用影棚预约、正片拍摄、展会场照、会员充值及兑换码（v1.2.0 新增）服务。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          <b>第一部分为隐私政策</b>，严格遵循合法、正当、必要和诚信原则，说明我们收集、使用、存储及保护用户个人信息的规则；
          <b>第二部分为免责条款与服务规则</b>，约定服务合同的成立、履约、取消、兑换码权益使用及责任限制。
        </p>
      </div>

      <div className="note mb16">
        <b>第一部分　隐私政策（依据《个人信息保护法》）</b>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第一条　个人信息的收集与使用</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          我们仅出于提供摄影预约与会员服务的明确、合理目的收集最少必要的个人信息：
        </p>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li><b>账号与联系方式</b>：称呼（CN/QQ）、手机号码（用于订单匹配、取件码验证与通知）；</li>
          <li><b>预约与服务信息</b>：预约日期、档期、角色/主题、服装场景需求及后台备注；</li>
          <li><b>会员与兑换码信息</b>：会员卡剩余次数、兑换码（Coupon Code）绑定记录、次数消费流水；</li>
          <li><b>设备与安全保护</b>：IP 地址、User-Agent、Turnstile 人机验证信号（用于拦截恶意攻击与脚本刷单）。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第二条　知情同意与用户权利</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          依据《个人信息保护法》第十五条至二十三条，用户享有查阅、复制、更正、补充、删除个人信息及撤回同意的权利：
        </p>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li><b>查阅与复制</b>：用户可通过“手机号 + 取件码”在“会员中心”及“我的预约”随时查阅信息与消费明细；</li>
          <li><b>删除与注销</b>：用户有权联系客服申请删除个人数据或注销账号（依法需留存的交易凭证除外）；</li>
          <li><b>撤回同意</b>：用户可撤回对可选个人信息收集的授权，撤回不影响在此之前基于授权开展的处理活动。</li>
        </ul>
      </div>

      <div className="note mb16" style={{ marginTop: 28 }}>
        <b>第二部分　免责条款与服务规则（依据《民法典》及《消保法》）</b>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第一条　定金与退款规则（《民法典》履约定金）</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          依据《民法典》第五百八十六条、五百八十七条关于定金的规定：
        </p>
        <ul className="fs13" style={{ lineHeight: 2, paddingLeft: 20 }}>
          <li>拍摄日前 <b>7 天（含第 7 天）</b> 取消预约的，定金全额无条件退还；</li>
          <li>拍摄日前不足 7 天取消或因用户原因未到场的，定金不予退还，作为档期占用损失之补偿；</li>
          <li>因本店原因无法提供服务的，本店双倍返还定金或协商改期。</li>
        </ul>
      </div>

      <div className="card card-pad mb16">
        <div className="h3">第二条　兑换码系统与会员次卡规则（v1.2.0 规范）</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （一）<b>兑换码使用</b>：兑换码（Coupon Code）须在登录会员中心后绑定账号兑换，兑换后根据模版配置生成对应权益批次（如影棚种类、次数、抵扣时长、场照张数等）。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （二）<b>有效期与作废</b>：兑换码模版本身及兑换后生成的批次均具备明确有效期（默认 365 天），逾期未使用的兑换码或批次自动作废，不予折现。
        </p>
        <p className="fs13" style={{ lineHeight: 2 }}>
          （三）<b>禁止不正当兑换</b>：严禁利用脚本爆破、漏洞非法生成或兑换兑换码。一经查实，本店有权冻结相关账号并作废违规批次。
        </p>
      </div>

      <div className="card card-pad">
        <div className="h3">第三条　联系方式与监督</div>
        <p className="fs13" style={{ lineHeight: 2 }}>
          运营主体：南阳尘光映画摄影工作室<br />
          联系电话：17319727263（微信同号）<br />
          个人信息保护与条款咨询响应时限：十五个工作日内。
        </p>
      </div>
    </div>
  )
}
