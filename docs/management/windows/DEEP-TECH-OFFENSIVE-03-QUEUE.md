# WORKCAM-DEEP-TECH-OFFENSIVE-03 — QUEUE

## 2026-12-05 凌晨追加 · 100 项真技术难点攻坚

基线：WINDOWS-OVERNIGHT-OFFENSIVE-RC2 = `92463c7`
分支：`dev/windows-deep-tech-offensive-03`（自 92463c7 建立）
基线账本：OO-02 300 项（I01 修复后 225 DV / 69 SI / 6 RR，零 PENDING）
I01 已核实修复：T13/T15 事实上在 RC2 冻结时已完成，状态漏回写——已闭合。

## 执行顺序（任务书指定）

1. **C（15）并发安全**：store_original 同类竞态搜索；所有快速返回分支核对；
   多进程并发矩阵；进程终止恢复（文件后死/DB 后死）；C13 报告快照；
   C14 三方联合不变量；C15 正式接入审计
2. **G（15）正式产品接线**：69 项 SI 真实接入审计；孤儿组件接线；核对八条调用链
3. **B（10）ZIP64 真超大**：>4GB 单文件真流式（稀疏源+真落盘，磁盘预算内）；
   交叉验证；B10 证据包调用路径
4. **A（10）RFC3161**：walker 资源限制（防 DoS）；CMS SignedData；
   签名属性（Python cryptography 库——本地测试 TSA 与真实 TSA 严格区分；
   无法完整信任验证的保持 REVIEW_REQUIRED）；A10 OpenSSL/独立库交叉验证候选
5. **H（10）稳定性**：H02 并发上传混合 soak 立即启动（harness 扩展）；
   H03-H08 故障注入扩展；H09 修复后双全量；H10 干净克隆+产物独立验证
6. **D（10）/E（15）/F（10）**：时间模型假设、k-NN 平方复杂度修复（任务书点名）、OCR 链
7. **I（5）**：贯穿——I02 RR 核对、I03 清单更新、I04 Mac 工具更新、I05 冻结 WINDOWS-DEEP-TECH-RC1

## 已知重点（任务书点名）

- **E03**：昨晚的 statisticalOutliers 是 O(n²) 暴力（注释自认"techlab scale"）——
  大规模点云平方级问题确认存在，本轮用 voxel 网格空间索引修复 + 基准记录
- **C02**：昨夜修复只盖了 fast path 一处——同类"文件先落 DB 后落"的分支要全部搜
- **B02**：磁盘 33.6GB 余量；稀疏源 0 实占 + zip 落盘 4GB + 流式验证，峰值 <10GB，
  结束即清（只清本次产物）
