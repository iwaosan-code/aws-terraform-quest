# QUEST 017：Auroraの仕組みを探れ

## 目的

Amazon Auroraのクラスタ構成、共有ストレージ、WriterとReaderの役割、フェイルオーバーの仕組みを理解する。

## 構成

- VPC
- Private Subnet × 2（異なるAZ）
- Route Table
- Security Group
- VPC Endpoint（SSM / SSMMessages / S3）
- EC2（Amazon Linux 2023 / t3.micro）
- IAM Role
- Aurora PostgreSQL 15
  - DB Cluster × 1
  - DB Instance × 2（db.t4g.medium）
  - Writer：ap-northeast-1a
  - Reader：ap-northeast-1c
  - ※WriterとReaderは初期構築時の配置

## 実施内容

1. TerraformによるAuroraクラスタの構築
2. Session ManagerによるPrivate EC2への接続
3. PostgreSQLクライアントのインストール
4. Writerエンドポイント経由でのデータ登録
5. Readerエンドポイント経由でのデータ参照
6. Readerへの書き込み制限の確認
7. マネジメントコンソールからの手動フェイルオーバー
8. WriterとReaderの役割交代の確認
9. 同一Writerエンドポイントでの再接続
10. フェイルオーバー後のデータ維持と書き込み確認
11. Terraform planによる差分確認
12. Terraform destroyによるリソース削除

## RDSとAuroraの違い

| 項目 | 通常のRDS PostgreSQL | Aurora PostgreSQL |
|---|---|---|
| Terraformリソース | aws_db_instance | aws_rds_cluster / aws_rds_cluster_instance |
| ストレージ | DBインスタンスに紐づく | クラスタ内で共有 |
| ストレージ冗長性 | 構成による | 3AZ・6コピー |
| 読み取り負荷分散 | リードレプリカ | Aurora Reader |
| フェイルオーバー | Multi-AZ構成などで対応 | ReaderをWriterに昇格 |
| 料金 | インスタンス・ストレージなど | インスタンス・共有ストレージ・I/Oなど（Standard構成） |

## トラブルシューティング

### Auroraへの接続タイムアウト

PostgreSQLクライアントからAuroraへの接続がタイムアウトした。

以下の項目を確認したが、AWS側のネットワーク設定に問題は見つからなかった。

- DNS名前解決
- Security Group
- Network ACL
- Route Table
- TCP接続
- VPC Reachability Analyzer

Reachability Analyzerでは到達可能と判定された。

最終的に、ip route getで通信元IPアドレスを確認したことで、Private EC2ではなくCloudShell上でコマンドを実行していたことが判明した。

Session ManagerでPrivate EC2に接続し直すことで解決した。

### 教訓

- 障害調査では、最初にコマンドの実行環境を確認する。
- Reachability Analyzerはネットワーク構成を分析するものであり、実際にパケットを送信するわけではない。
- Terraform管理外で作成したリソースは別途削除する必要がある。

## 学んだこと

- Auroraはコンピューティング層とストレージ層が分離されている。
- Writerが1台だけでも、ストレージの3AZ・6コピーは維持される。
- Readerは読み取り負荷の分散とDBインスタンスの可用性向上を目的としている。
- フェイルオーバー後もクラスタのWriterエンドポイントは変わらない。
- Terraform planはAWS APIを通じて実際のリソースの状態を確認する。
- WriterとReaderの役割交代は、今回のTerraform構成では変更対象にならない。
- コードの肥大化や構成の再利用を通じて、ファイル分割・モジュール化の必要性を感じた。

## 実行結果

- terraform validate：成功
- terraform plan：23 to add
- terraform apply：成功
- Writer / Reader動作確認：成功
- フェイルオーバー：成功
- フェイルオーバー後のplan：No changes
- terraform destroy：成功
- Reachability Analyzer：削除済み

## Status

CLEAR