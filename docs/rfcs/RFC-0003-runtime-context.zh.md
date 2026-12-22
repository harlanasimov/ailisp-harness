# RFC-0003：智能体运行时与上下文管理

- **状态：** 草案（Draft）
- **版本：** 0.1
- **日期：** 2026-12-22
- **依赖：** RFC-0001 — AILisp Harness 架构
- **依赖：** RFC-0002 — 模型网关与提供方协议
- **目标实现：** Common Lisp / SBCL
- **对象模型：** CLOS
- **并发：** Bordeaux-Threads
- **持久化：** PostgreSQL
- **执行模型：** 事件驱动的智能体循环

---

# 1. 摘要

本 RFC 规定了 AILisp Harness 的智能体运行时（Agent Runtime）与上下文管理（Context Management）子系统。

智能体运行时负责通过受控、可观测、可中断且可恢复的执行生命周期来执行 AI 智能体。

它定义了：

1. 智能体与智能体定义（Agent Definition）。
2. 智能体运行时上下文。
3. 智能体状态机。
4. 任务状态机。
5. 智能体循环与执行控制。
6. 上下文组装与上下文窗口管理。
7. 与模型网关的集成。
8. 流式响应消费。
9. 工具执行周期。
10. 智能体交接与委派。
11. 智能体中断与取消。
12. 检查点与恢复。
13. 智能体生命周期钩子与中间件。
14. 智能体配置与策略。
15. 可观测性与执行追踪。

智能体运行时**必须**使用 RFC-0002 中定义、与提供方无关的接口。

它**不得**依赖特定提供方的 API，也不得直接实现模型通信。

智能体运行时还**必须**将外部能力的执行委派给工具运行时（Tool Runtime），且**不得**直接执行任意外部命令。

初始实现**应该**是一个基于 SBCL、CLOS 和 Bordeaux-Threads 构建的单进程模块化运行时。

架构**必须**为未来版本中将智能体执行迁移到外部工作进程保留可能性。

---

# 2. 目标

智能体运行时**必须**提供：

- 显式的智能体定义。
- 显式的智能体与任务生命周期管理。
- 可复用的智能体执行循环。
- 从消息、指令、工具、记忆和任务状态组装上下文。
- 模型网关集成。
- 流式响应消费。
- 工具调用编排。
- 工具授权集成。
- 多轮推理与执行。
- 执行预算与终止条件。
- 智能体到智能体的委派。
- 任务中断与取消。
- 执行检查点。
- 进程或工作进程故障后的恢复。
- 结构化错误与可恢复条件。
- 执行追踪与可观测性。

架构**应该**支持：

- 持久化智能体会话。
- 多个并发智能体。
- 分层智能体委派。
- 动态智能体配置。
- 上下文压缩与摘要。
- 记忆检索。
- 人工审批与干预。
- 不同的执行后端。
- 长时间运行的任务。
- 基于 REPL 的交互式智能体开发。

---

# 3. 非目标

智能体运行时不负责：

- 特定提供方的模型通信。
- 模型协议序列化。
- 提供方身份认证。
- 实际工具实现。
- 长期记忆存储实现。
- 任意 shell 命令执行。
- 容器生命周期管理。
- 分布式调度。
- GPU 调度。
- 模型训练。
- 模型微调。

这些职责属于其他子系统。

智能体运行时通过显式接口协调这些组件。

---

# 4. 架构原则

## 4.1 智能体作为执行实体

智能体不仅仅是一个系统提示词加上一次 LLM 调用。

智能体是一个受管理的执行实体，具有：

- 身份。
- 定义。
- 配置。
- 运行时状态。
- 当前任务。
- 上下文。
- 能力。
- 执行预算。
- 生命周期。
- 可观测性。

## 4.2 任务与智能体是不同的概念

智能体表示一个具备执行能力的实体。

任务表示一个工作单元。

一个智能体**可以**按顺序执行多个任务。

一个任务**可以**被委派给另一个智能体。

一个智能体**可以**在没有活动任务的情况下存在。

智能体状态**不得**直接从任务状态推断。

## 4.3 上下文是显式的

发送给模型的完整上下文**必须**在每次模型调用时显式构造。

运行时**不得**假定模型提供方会保留对话状态。

上下文组装**必须**为每次调用生成一个不可变快照。

## 4.4 执行是可中断的

每一个长时间运行的执行**必须**支持：

- 取消。
- 截止时间过期。
- 步骤限制。
- Token 预算。
- 工具调用限制。
- 在已配置情况下的人工干预。

## 4.5 执行是可恢复的

运行时**必须**区分：

- 内存中的实时执行状态。
- 持久化的执行状态。
- 可重建的模型上下文。
- 外部副作用。
- 不可恢复的在途操作。

运行时**不得**假定 SBCL 镜像是业务状态的持久化权威来源。

## 4.6 显式控制流

智能体循环**必须**实现为显式状态机。

它**不得**依赖无界的递归 LLM 调用模式。

每一次模型调用、工具执行、交接和上下文更新**必须**是可观测的。

---

# 5. 高层架构

```text
                       Application
                           |
                           v
                  +-------------------+
                  |   Agent Runtime   |
                  +-------------------+
                           |
             +-------------+-------------+
             |             |             |
             v             v             v
        Agent Manager  Task Manager  Session Manager
             |             |             |
             +-------------+-------------+
                           |
                           v
                    Agent Executor
                           |
             +-------------+-------------+
             |             |             |
             v             v             v
        Agent Loop    Context Engine  Execution Control
             |             |             |
             |             v             |
             |       Context Assembly    |
             |       Context Window      |
             |       Context Snapshot    |
             |                           |
             v                           |
        Model Gateway                    |
        (RFC-0002)                       |
             |                           |
             v                           |
        Model Response                   |
        Stream Events                    |
             |                           |
             v                           |
        Response Processor               |
             |                           |
       +-----+------+                    |
       |            |                    |
       v            v                    |
   Tool Calls   Final Response           |
       |                                 |
       v                                 |
   Tool Runtime                          |
       |                                 |
       v                                 |
   Tool Results                          |
       |                                 |
       +---------------+-----------------+
                       |
                       v
                Execution Journal
                       |
                       v
                 Persistence
```

---

# 6. 包组织

初始 ASDF 系统**应该**使用：

```text
ailisp-harness-agents/
├── package.lisp
├── agents.asd
│
├── definitions/
│   ├── agent-definition.lisp
│   ├── agent-factory.lisp
│   ├── agent-config.lisp
│   └── agent-registry.lisp
│
├── runtime/
│   ├── agent.lisp
│   ├── agent-manager.lisp
│   ├── agent-executor.lisp
│   ├── execution-context.lisp
│   ├── lifecycle.lisp
│   └── supervisor.lisp
│
├── tasks/
│   ├── task.lisp
│   ├── task-manager.lisp
│   ├── task-state.lisp
│   ├── task-result.lisp
│   └── task-scheduler.lisp
│
├── loop/
│   ├── agent-loop.lisp
│   ├── loop-state.lisp
│   ├── step-executor.lisp
│   ├── response-processor.lisp
│   └── termination.lisp
│
├── context/
│   ├── context.lisp
│   ├── context-assembler.lisp
│   ├── context-builder.lisp
│   ├── context-window.lisp
│   ├── context-snapshot.lisp
│   ├── context-strategy.lisp
│   └── context-compaction.lisp
│
├── tools/
│   ├── tool-orchestrator.lisp
│   ├── tool-call-handler.lisp
│   ├── tool-result-handler.lisp
│   └── approval.lisp
│
├── delegation/
│   ├── handoff.lisp
│   ├── delegation.lisp
│   ├── child-agent.lisp
│   └── result-aggregation.lisp
│
├── interruption/
│   ├── cancellation.lisp
│   ├── pause-resume.lisp
│   └── deadlines.lisp
│
├── recovery/
│   ├── checkpoint.lisp
│   ├── journal.lisp
│   ├── recovery-manager.lisp
│   └── replay.lisp
│
├── middleware/
│   ├── middleware.lisp
│   └── pipeline.lisp
│
├── observability/
│   ├── events.lisp
│   ├── tracing.lisp
│   └── metrics.lisp
│
└── tests/
    ├── lifecycle-tests.lisp
    ├── loop-tests.lisp
    ├── context-tests.lisp
    ├── tool-tests.lisp
    ├── handoff-tests.lisp
    ├── recovery-tests.lisp
    └── integration-tests.lisp
```

包边界**必须**反映在 ASDF 系统或显式包依赖中。

**必须**避免循环依赖。

---

# 7. 核心领域模型

## 7.1 智能体定义

智能体定义描述应如何实例化智能体。

它是可复用的配置对象，而不是正在运行的智能体。

```lisp
(defclass agent-definition ()
  ((id
    :initarg :id
    :reader agent-definition-id)

   (name
    :initarg :name
    :reader agent-definition-name)

   (description
    :initarg :description
    :initform nil
    :reader agent-definition-description)

   (instructions
    :initarg :instructions
    :reader agent-definition-instructions)

   (model-policy
    :initarg :model-policy
    :reader agent-definition-model-policy)

   (tools
    :initarg :tools
    :initform nil
    :reader agent-definition-tools)

   (skills
    :initarg :skills
    :initform nil
    :reader agent-definition-skills)

   (context-policy
    :initarg :context-policy
    :initform nil
    :reader agent-definition-context-policy)

   (execution-policy
    :initarg :execution-policy
    :initform nil
    :reader agent-definition-execution-policy)

   (handoff-policy
    :initarg :handoff-policy
    :initform nil
    :reader agent-definition-handoff-policy)

   (metadata
    :initarg :metadata
    :initform nil
    :reader agent-definition-metadata)))
```

智能体定义在注册后**必须**不可变。

修改**应该**创建新的定义版本。

## 7.2 智能体实例

```lisp
(defclass agent ()
  ((id
    :initarg :id
    :reader agent-id)

   (definition
    :initarg :definition
    :reader agent-definition)

   (state
    :initarg :state
    :initform :created
    :accessor agent-state)

   (current-task
    :initform nil
    :accessor agent-current-task)

   (session
    :initarg :session
    :initform nil
    :accessor agent-session)

   (runtime-context
    :initarg :runtime-context
    :reader agent-runtime-context)

   (execution-context
    :initform nil
    :accessor agent-execution-context)

   (parent-agent-id
    :initarg :parent-agent-id
    :initform nil
    :reader agent-parent-id)

   (children
    :initform nil
    :accessor agent-children)

   (created-at
    :initarg :created-at
    :reader agent-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor agent-metadata)))
```

智能体身份在检查点与恢复过程中**必须**保持稳定。

## 7.3 智能体会话

智能体会话将相关任务和对话历史分组。

```lisp
(defclass agent-session ()
  ((id
    :initarg :id
    :reader session-id)

   (agent-id
    :initarg :agent-id
    :reader session-agent-id)

   (messages
    :initform nil
    :accessor session-messages)

   (status
    :initarg :status
    :initform :active
    :accessor session-status)

   (created-at
    :initarg :created-at
    :reader session-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor session-metadata)))
```

会话**可以**是持久化的。

**不得**假定会话与智能体的实时执行上下文完全相同。

## 7.4 智能体执行上下文

执行上下文表示执行智能体所需的实时状态。

```lisp
(defclass agent-execution-context ()
  ((agent
    :initarg :agent
    :reader execution-context-agent)

   (task
    :initarg :task
    :reader execution-context-task)

   (context
    :initarg :context
    :accessor execution-context-context)

   (loop-state
    :initarg :loop-state
    :accessor execution-context-loop-state)

   (cancellation-token
    :initarg :cancellation-token
    :reader execution-context-cancellation-token)

   (budget
    :initarg :budget
    :accessor execution-context-budget)

   (journal
    :initarg :journal
    :reader execution-context-journal)

   (started-at
    :initarg :started-at
    :reader execution-context-started-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor execution-context-metadata)))
```

执行上下文**必须**限定在单个活动执行范围内。

它**不得**在并发任务之间共享。

---

# 8. 智能体状态机

## 8.1 智能体状态

智能体生命周期**必须**支持：

```text
CREATED
   |
   v
INITIALIZING
   |
   v
READY
   |
   v
RUNNING
   |
   +---------------------+
   |                     |
   v                     v
WAITING               PAUSING
   |                     |
   v                     v
RUNNING                PAUSED
                         |
                         v
                       RUNNING

RUNNING
   |
   +------> STOPPING
   |           |
   |           v
   |         STOPPED
   |
   +------> FAILED
   |
   +------> DISPOSED
```

权威状态枚举为：

```lisp
(:created
 :initializing
 :ready
 :running
 :waiting
 :pausing
 :paused
 :stopping
 :stopped
 :failed
 :disposed)
```

## 8.2 状态语义

| 状态 | 含义 |
|---|---|
| created | 智能体实例已存在 |
| initializing | 正在初始化依赖项与运行时资源 |
| ready | 智能体可以接受任务 |
| running | 智能体正在主动执行 |
| waiting | 智能体正在等待工具、子智能体、人工或外部事件 |
| pausing | 智能体正在转换到安全暂停点 |
| paused | 智能体执行已挂起 |
| stopping | 智能体正在终止 |
| stopped | 智能体已正常停止 |
| failed | 智能体执行失败 |
| disposed | 智能体资源已释放 |

## 8.3 有效转换

| 源状态 | 目标状态 | 条件 |
|---|---|---|
| created | initializing | initialize-agent |
| initializing | ready | 初始化成功 |
| initializing | failed | 初始化失败 |
| ready | running | 任务执行开始 |
| running | waiting | 等待外部结果 |
| waiting | running | 外部结果到达 |
| running | pausing | 已请求暂停 |
| pausing | paused | 已创建安全检查点 |
| paused | running | 已请求恢复 |
| running | stopping | 已请求停止 |
| waiting | stopping | 已请求停止 |
| paused | stopping | 已请求停止 |
| stopping | stopped | 清理成功 |
| running | failed | 不可恢复的执行失败 |
| waiting | failed | 不可恢复的等待失败 |
| stopped | disposed | dispose-agent |
| failed | disposed | dispose-agent |

智能体**不得**直接从 `failed` 转换到 `running`。

恢复**必须**创建新的执行尝试，或按照恢复协议显式还原检查点。

## 8.4 状态转换 API

```lisp
(defgeneric transition-agent
    (agent new-state &key reason metadata))

(defgeneric valid-agent-transition-p
    (agent old-state new-state))
```

每次成功的状态转换**必须**生成一个智能体生命周期事件。

无效转换**必须**发出 `invalid-agent-state-transition` 信号。

---

# 9. 任务状态机

## 9.1 任务类

```lisp
(defclass agent-task ()
  ((id
    :initarg :id
    :reader task-id)

   (description
    :initarg :description
    :reader task-description)

   (input
    :initarg :input
    :initform nil
    :reader task-input)

   (state
    :initarg :state
    :initform :created
    :accessor task-state)

   (assigned-agent-id
    :initarg :assigned-agent-id
    :initform nil
    :accessor task-assigned-agent-id)

   (parent-task-id
    :initarg :parent-task-id
    :initform nil
    :reader task-parent-id)

   (result
    :initform nil
    :accessor task-result)

   (error
    :initform nil
    :accessor task-error)

   (budget
    :initarg :budget
    :initform nil
    :accessor task-budget)

   (deadline
    :initarg :deadline
    :initform nil
    :reader task-deadline)

   (created-at
    :initarg :created-at
    :reader task-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor task-metadata)))
```

## 9.2 任务状态

```lisp
(:created
 :queued
 :assigned
 :running
 :waiting
 :paused
 :completed
 :failed
 :cancelled
 :blocked)
```

## 9.3 任务转换表

| 源状态 | 目标状态 |
|---|---|
| created | queued |
| created | assigned |
| queued | assigned |
| assigned | running |
| running | waiting |
| waiting | running |
| running | paused |
| paused | running |
| running | completed |
| running | failed |
| running | cancelled |
| waiting | failed |
| waiting | cancelled |
| assigned | cancelled |
| queued | cancelled |
| waiting | blocked |
| blocked | queued |
| paused | cancelled |

任务**必须**恰好具有一个终态：

- completed
- failed
- cancelled

任务**不得**从终态转换出去。

## 9.4 任务结果

```lisp
(defclass task-result ()
  ((task-id
    :initarg :task-id
    :reader task-result-task-id)

   (status
    :initarg :status
    :reader task-result-status)

   (content
    :initarg :content
    :initform nil
    :reader task-result-content)

   (artifacts
    :initarg :artifacts
    :initform nil
    :reader task-result-artifacts)

   (metadata
    :initarg :metadata
    :initform nil
    :reader task-result-metadata)))
```

已完成的任务**必须**具有结果对象。

失败的任务**必须**保留结构化错误。

---

# 10. 智能体生命周期 API

**必须**提供以下公共 API：

```lisp
(defgeneric make-agent
    (runtime definition &key session parent-agent metadata))

(defgeneric initialize-agent (agent))

(defgeneric start-agent (agent))

(defgeneric stop-agent
    (agent &key reason timeout))

(defgeneric pause-agent
    (agent &key reason))

(defgeneric resume-agent (agent))

(defgeneric dispose-agent (agent))

(defgeneric agent-health (agent))
```

生命周期操作在切实可行时**必须**幂等。

`dispose-agent` **必须**释放智能体拥有的资源，但除非显式请求，**不得**删除持久化会话历史。

初始化失败**必须**触发对部分已初始化资源的清理。

---

# 11. 智能体循环

## 11.1 目的

智能体循环是核心执行机制。

它协调：

1. 任务初始化。
2. 上下文组装。
3. 模型调用。
4. 流消费。
5. 响应解释。
6. 工具执行。
7. 上下文更新。
8. 终止评估。
9. 检查点创建。

## 11.2 智能体循环状态

```lisp
(defclass agent-loop-state ()
  ((step-number
    :initarg :step-number
    :initform 0
    :accessor loop-step-number)

   (model-call-count
    :initarg :model-call-count
    :initform 0
    :accessor loop-model-call-count)

   (tool-call-count
    :initarg :tool-call-count
    :initform 0
    :accessor loop-tool-call-count)

   (last-response
    :initform nil
    :accessor loop-last-response)

   (termination-reason
    :initform nil
    :accessor loop-termination-reason)

   (status
    :initarg :status
    :initform :ready
    :accessor loop-status)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor loop-metadata)))
```

## 11.3 智能体循环契约

智能体循环**必须**遵循以下逻辑算法：

```text
START TASK
    |
    v
VALIDATE EXECUTION POLICY
    |
    v
INITIALIZE EXECUTION CONTEXT
    |
    v
CHECK CANCELLATION AND BUDGET
    |
    v
ASSEMBLE MODEL CONTEXT
    |
    v
VALIDATE CONTEXT WINDOW
    |
    v
CALL MODEL GATEWAY
    |
    v
CONSUME RESPONSE / STREAM
    |
    v
PROCESS MODEL RESPONSE
    |
    +----------------------------+
    |                            |
    v                            v
FINAL RESPONSE                TOOL CALLS
    |                            |
    v                            v
COMPLETE TASK               AUTHORIZE TOOLS
                                 |
                                 v
                            EXECUTE TOOLS
                                 |
                                 v
                            APPEND RESULTS
                                 |
                                 v
                            CHECKPOINT
                                 |
                                 v
                            NEXT LOOP STEP
```

当发生以下任一情况时，循环**必须**终止：

- 最终响应被接受。
- 任务被取消。
- 任务截止时间过期。
- 执行预算耗尽。
- 达到最大步骤数。
- 发生不可恢复的错误。
- 交接根据策略挂起或完成当前执行。

## 11.4 核心 API

```lisp
(defgeneric run-agent
    (agent task &key execution-options))

(defgeneric execute-agent-step
    (agent execution-context))

(defgeneric handle-agent-response
    (agent execution-context response))

(defgeneric handle-agent-error
    (agent execution-context condition))

(defgeneric evaluate-termination
    (agent execution-context response))

(defgeneric finalize-agent-task
    (agent execution-context result))
```

`run-agent` **必须**返回任务结果，或发出类型化执行条件信号。

## 11.5 循环伪代码

```lisp
(defun run-agent-loop (agent execution-context)
  (loop
    do
       (check-execution-control execution-context)

       (when (execution-budget-exhausted-p
              execution-context)
         (return
           (terminate-task
            execution-context
            :reason :budget-exhausted)))

       (let* ((snapshot
                (assemble-context
                 agent
                 execution-context))

              (request
                (build-model-request
                 agent
                 execution-context
                 snapshot))

              (response
                (complete
                 (agent-model-gateway agent)
                 request
                 :policy
                 (agent-model-policy agent))))

         (record-model-response
          execution-context
          response)

         (let ((decision
                 (handle-agent-response
                  agent
                  execution-context
                  response)))

           (case decision
             (:continue
              (checkpoint-execution
               execution-context))

             (:completed
              (return
                (finalize-agent-task
                 agent
                 execution-context
                 response)))

             (:waiting
              (return
                (suspend-execution
                 execution-context)))

             (:handoff
              (return
                (execute-agent-handoff
                 agent
                 execution-context)))

             (:failed
              (error
               'agent-execution-error)))))))
```

本伪代码描述控制流，而非强制的函数分解。

实现**必须**确保流式与非流式模型调用产生等价的规范化执行语义。

---

# 12. 响应处理

## 12.1 响应类型

智能体运行时**必须**解释来自 RFC-0002 的规范化模型响应（Model Response）对象。

响应处理器**必须**区分：

- 普通助手文本。
- 工具调用。
- 拒绝。
- 结构化输出。
- 多模态输出。
- 不完整输出。
- 提供方错误。

## 12.2 响应决策

```lisp
(defclass agent-response-decision ()
  ((action
    :initarg :action
    :reader decision-action)

   (payload
    :initarg :payload
    :initform nil
    :reader decision-payload)

   (metadata
    :initarg :metadata
    :initform nil
    :reader decision-metadata)))
```

支持的动作：

```lisp
(:continue
 :completed
 :waiting
 :handoff
 :failed)
```

决策**必须**由智能体运行时逻辑生成，而不得仅根据提供方的 finish-reason 字符串推断。

## 12.3 最终响应

模型响应**不得**仅因其包含助手文本就自动完成任务。

任务完成**必须**遵循智能体定义的完成策略。

默认策略**应该**将具有有效 stop 结束原因且没有待处理工具调用的普通助手响应视为候选最终答案。

智能体运行时**必须**记录完成决策。

---

# 13. 上下文管理

## 13.1 目的

上下文管理为每次调用构造确切的模型输入。

它负责组合：

- 系统指令。
- 开发者指令。
- 智能体指令。
- 任务描述。
- 用户输入。
- 对话历史。
- 工具定义。
- 工具结果。
- 检索到的记忆。
- 相关产物。
- 策略允许的运行时元数据。

上下文管理**不得**直接调用模型提供方。

## 13.2 上下文对象

```lisp
(defclass agent-context ()
  ((messages
    :initarg :messages
    :initform nil
    :accessor context-messages)

   (tools
    :initarg :tools
    :initform nil
    :accessor context-tools)

   (memory-references
    :initarg :memory-references
    :initform nil
    :accessor context-memory-references)

   (artifacts
    :initarg :artifacts
    :initform nil
    :accessor context-artifacts)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor context-metadata)

   (created-at
    :initarg :created-at
    :reader context-created-at)))
```

`agent-context` 是中间对象。

在转换为上下文快照后，**不得**再修改它。

## 13.3 上下文快照

```lisp
(defclass context-snapshot ()
  ((id
    :initarg :id
    :reader snapshot-id)

   (messages
    :initarg :messages
    :reader snapshot-messages)

   (tools
    :initarg :tools
    :reader snapshot-tools)

   (token-estimate
    :initarg :token-estimate
    :reader snapshot-token-estimate)

   (source-revisions
    :initarg :source-revisions
    :initform nil
    :reader snapshot-source-revisions)

   (created-at
    :initarg :created-at
    :reader snapshot-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :reader snapshot-metadata)))
```

上下文快照**必须**不可变。

每次模型请求**必须**引用用于构造该请求的快照。

这支持可重现性、调试和恢复。

## 13.4 上下文组装流水线

```text
Agent Definition
       |
       v
System Instructions
       |
       v
Developer Instructions
       |
       v
Task Context
       |
       v
Conversation History
       |
       v
Memory Retrieval
       |
       v
Tool Definitions
       |
       v
Artifact References
       |
       v
Context Policy
       |
       v
Token Estimation
       |
       v
Context Window Management
       |
       v
Context Snapshot
       |
       v
Model Request
```

指令的确切顺序**必须**是确定性的。

初始默认顺序**应该**为：

1. 系统指令。
2. 开发者指令。
3. 智能体指令。
4. 任务特定指令。
5. 对话历史。
6. 检索到的记忆。
7. 当前用户输入或任务更新。

在受支持的情况下，工具定义**必须**通过模型请求的 `tools` 字段提供，而不是嵌入为普通文本。

提供方特定的消息约束**必须**由 RFC-0002 适配器处理。

## 13.5 上下文构建器 API

```lisp
(defgeneric build-context
    (agent execution-context))

(defgeneric assemble-context
    (agent execution-context))

(defgeneric create-context-snapshot
    (context))

(defgeneric validate-context
    (agent context))

(defgeneric estimate-context-tokens
    (agent context))

(defgeneric compact-context
    (agent context policy))
```

## 13.6 上下文来源

上下文来源**应该**实现公共接口：

```lisp
(defclass context-source ()
  ((name
    :initarg :name
    :reader context-source-name)

   (priority
    :initarg :priority
    :initform 100
    :reader context-source-priority)

   (required-p
    :initarg :required-p
    :initform nil
    :reader context-source-required-p)

   (policy
    :initarg :policy
    :initform nil
    :reader context-source-policy)))
```

```lisp
(defgeneric load-context-source
    (source agent execution-context))
```

初始上下文来源类型**应该**包括：

- 智能体指令。
- 任务输入。
- 对话历史。
- 记忆检索。
- 工具目录。
- 产物引用。
- 外部任务元数据。

上下文来源**必须**具有确定性顺序。

失败的可选来源**可以**被跳过，并产生可观测警告。

失败的必需来源**必须**阻止模型请求继续进行。

## 13.7 上下文窗口管理

上下文窗口管理器**必须**强制执行所选模型的上下文窗口限制。

上下文总预算**必须**为以下内容预留容量：

- 输入消息。
- 工具定义。
- 提供方开销。
- 输出 Token。
- 安全余量。

**必须**区分以下值：

```text
model context window
available input token budget
estimated input tokens
reserved output tokens
actual provider-reported tokens
```

请求完成后，网关的实际用量信息**必须**被视为权威。

## 13.8 上下文压缩

初始实现**应该**支持：

1. 滑动窗口。
2. 按策略截断消息。
3. 显式摘要。
4. 工具结果压缩。
5. 记忆引用替换。

压缩**必须**保留：

- 系统指令。
- 开发者指令。
- 当前任务需求。
- 待处理工具调用及其匹配结果。
- 相关安全和授权信息。
- 必需的结构化数据。

压缩**不得**静默移除未解决的工具调用。

摘要**必须**表示为带有来源元数据的新 Message IR 条目。

原始消息**必须**可通过会话历史或持久化存储恢复。

## 13.9 上下文来源信息

每个上下文组件**应该**记录：

- 来源类型。
- 来源标识符。
- 来源修订版本。
- 检索时间戳。
- 包含原因。
- 信任分类。

这是调试以及后续评估上下文质量所必需的。

---

# 14. 模型网关集成

智能体运行时**必须**使用 RFC-0002 定义的公共 API。

主要集成点为：

```lisp
(complete gateway request :policy policy)

(stream-complete gateway request :policy policy)
```

智能体运行时**不得**直接实例化提供方适配器。

## 14.1 请求构造

```lisp
(defgeneric build-model-request
    (agent execution-context snapshot))
```

此函数**必须**：

1. 将上下文快照消息转换为 RFC-0002 Message IR。
2. 附加可用的工具定义。
3. 选择已配置的模型策略。
4. 应用采样参数。
5. 应用输出限制。
6. 附加关联与执行元数据。
7. 保留所需模态。
8. 返回有效的模型请求。

## 14.2 流式消费

启用流式传输时，智能体运行时**必须**消费 RFC-0002 流事件。

响应处理器**应该**发出对应的智能体运行时事件：

```text
agent.model.started
agent.model.first-token
agent.model.text-delta
agent.model.tool-call-started
agent.model.tool-call-completed
agent.model.completed
agent.model.failed
```

运行时**可以**将文本增量转发到用户界面，而无需等待整个模型响应完成。

然而，不完整的工具调用参数**不得**作为可执行的工具请求暴露。

## 14.3 流中断

如果智能体在消费模型流时被取消：

1. **必须**检查智能体取消令牌。
2. **必须**调用 `cancel-stream`。
3. 在受支持的情况下，**必须**取消底层传输。
4. 部分输出**必须**标记为不完整。
5. 执行日志**必须**记录该中断。
6. 在安全时，运行时**必须**创建恢复检查点。

部分输出**不得**被视为已完成的助手消息。

---

# 15. 工具执行周期

## 15.1 职责分离

智能体运行时编排工具执行。

工具运行时实现并执行工具。

RFC-0002 定义工具调用与工具结果表示。

工具运行时拥有：

- 工具注册表。
- 能力授权。
- 输入验证。
- 工具调用。
- 执行隔离。
- 工具超时。
- 工具取消。
- 工具结果规范化。

## 15.2 工具编排器

```lisp
(defclass tool-orchestrator ()
  ((tool-runtime
    :initarg :tool-runtime
    :reader orchestrator-tool-runtime)

   (approval-manager
    :initarg :approval-manager
    :initform nil
    :reader orchestrator-approval-manager)

   (configuration
    :initarg :configuration
    :reader orchestrator-configuration)))
```

## 15.3 工具执行 API

```lisp
(defgeneric process-tool-calls
    (orchestrator agent execution-context tool-calls))

(defgeneric execute-tool-call
    (orchestrator agent execution-context tool-call))

(defgeneric authorize-tool-call
    (orchestrator agent execution-context tool-call))

(defgeneric collect-tool-results
    (orchestrator execution-context executions))
```

## 15.4 工具执行生命周期

```text
Model Response
      |
      v
Extract Tool Calls
      |
      v
Validate Tool Call Structure
      |
      v
Validate Tool Arguments
      |
      v
Check Tool Capability
      |
      v
Check Execution Policy
      |
      v
Human Approval Required?
      |
      +----------+
      |          |
     Yes         No
      |          |
      v          |
Await Approval  |
      |          |
      +----------+
      |
      v
Invoke Tool Runtime
      |
      v
Execute Tool
      |
      v
Normalize Tool Result
      |
      v
Append Tool Result Message
      |
      v
Checkpoint
      |
      v
Continue Agent Loop
```

## 15.5 工具执行不变量

以下规则**必须**成立：

1. 每个工具调用**必须**具有唯一的调用 ID。
2. 每个工具结果**必须**引用原始调用 ID。
3. 工具参数**必须**在执行前解析。
4. 工具授权**必须**在调用前完成。
5. 工具执行**必须**遵守任务的执行预算。
6. **必须**强制执行工具超时。
7. 工具错误**必须**规范化。
8. 工具调用**不得**仅因模型响应被重放而被执行两次。
9. 工具结果**必须**在下一次模型请求前记录。
10. 失败的工具调用**不得**表示为成功结果。

## 15.6 并行工具执行

运行时**可以**并发执行相互独立的工具调用。

并行执行**必须**由策略显式启用。

初始实现**应该**默认采用顺序执行。

启用并行执行时：

- 每个工具执行**必须**具有独立的执行上下文。
- 工具结果**必须**关联到其原始调用 ID。
- 插入到 Message IR 时，结果的顺序**必须**是确定性的。
- 冲突的副作用**必须**被阻止或受控。
- 取消**必须**传播到所有活动工具执行。

返回的工具结果顺序**应该**遵循原始工具调用顺序，而无论完成顺序如何。

## 15.7 人工审批

高风险工具**可以**需要人工审批。

审批状态**必须**显式：

```lisp
(:not-required
 :pending
 :approved
 :rejected
 :expired
 :cancelled)
```

待处理的审批**必须**根据策略将任务置于 `:waiting` 或 `:blocked`。

审批**必须**绑定到：

- 智能体 ID。
- 任务 ID。
- 工具调用 ID。
- 工具名称。
- 已验证的参数。
- 过期截止时间。

如果审批后工具参数发生变化，审批**必须**失效。

---

# 16. 智能体交接与委派

## 16.1 目的

智能体交接允许一个智能体将工作委派给另一个智能体。

交接是一种受控的执行转移，而不是普通的模型工具调用。

目标智能体**必须**拥有自己的：

- 身份。
- 定义。
- 执行上下文。
- 能力。
- 任务。
- 预算。
- 生命周期。

## 16.2 交接类型

初始实现**必须**支持：

```lisp
(:delegate
 :handoff
 :parallel
 :consult)
```

语义：

| 类型 | 含义 |
|---|---|
| delegate | 父智能体分配一个子任务并等待其结果 |
| handoff | 父智能体转移执行所有权，并挂起或终止其当前执行 |
| parallel | 父智能体启动独立的子任务并继续执行 |
| consult | 父智能体向另一个智能体请求有界结果 |

## 16.3 交接请求

```lisp
(defclass agent-handoff-request ()
  ((id
    :initarg :id
    :reader handoff-id)

   (source-agent-id
    :initarg :source-agent-id
    :reader handoff-source-agent-id)

   (target-agent-id
    :initarg :target-agent-id
    :initform nil
    :reader handoff-target-agent-id)

   (target-definition-id
    :initarg :target-definition-id
    :initform nil
    :reader handoff-target-definition-id)

   (type
    :initarg :type
    :reader handoff-type)

   (task
    :initarg :task
    :reader handoff-task)

   (context-transfer
    :initarg :context-transfer
    :reader handoff-context-transfer)

   (budget
    :initarg :budget
    :initform nil
    :reader handoff-budget)

   (deadline
    :initarg :deadline
    :initform nil
    :reader handoff-deadline)

   (metadata
    :initarg :metadata
    :initform nil
    :reader handoff-metadata)))
```

`target-agent-id` 或 `target-definition-id` 中**必须**且只能提供一个。

## 16.4 上下文转移

交接**必须**使用显式的上下文转移对象。

```lisp
(defclass context-transfer ()
  ((messages
    :initarg :messages
    :initform nil
    :reader transfer-messages)

   (task-description
    :initarg :task-description
    :reader transfer-task-description)

   (artifacts
    :initarg :artifacts
    :initform nil
    :reader transfer-artifacts)

   (memory-references
    :initarg :memory-references
    :initform nil
    :reader transfer-memory-references)

   (allowed-capabilities
    :initarg :allowed-capabilities
    :initform nil
    :reader transfer-allowed-capabilities)

   (trust-boundaries
    :initarg :trust-boundaries
    :initform nil
    :reader transfer-trust-boundaries)

   (metadata
    :initarg :metadata
    :initform nil
    :reader transfer-metadata)))
```

子智能体**不得**自动继承父智能体的全部能力。

能力**必须**被显式授予。

父智能体**不得**转移隐藏的运行时凭据或对其内部状态的无限制访问权限。

## 16.5 交接状态

```lisp
(:created
 :validated
 :accepted
 :running
 :waiting
 :completed
 :failed
 :rejected
 :cancelled)
```

## 16.6 交接 API

```lisp
(defgeneric request-agent-handoff
    (agent execution-context request))

(defgeneric validate-agent-handoff
    (agent request))

(defgeneric accept-agent-handoff
    (target-agent request))

(defgeneric execute-agent-handoff
    (agent execution-context))

(defgeneric collect-handoff-result
    (agent handoff))

(defgeneric cancel-agent-handoff
    (handoff &key reason))
```

## 16.7 交接语义

对于 `:delegate`：

1. 父智能体创建子任务。
2. 目标智能体接受任务。
3. 父智能体进入 `:waiting`。
4. 子智能体执行。
5. 子智能体返回任务结果。
6. 父智能体接收结果。
7. 父智能体更新上下文。
8. 父智能体恢复其智能体循环。

对于 `:handoff`：

1. 父智能体创建交接请求。
2. 目标智能体接受该请求。
3. 指定任务的所有权根据执行策略被转移。
4. 父智能体挂起或完成其当前执行。
5. 目标智能体继续执行。
6. 结果针对原始任务持久化。

任务所有权**不得**重复。

对于 `:parallel`：

1. 父智能体创建子任务。
2. 子智能体独立执行。
3. 父智能体继续自身执行。
4. 通过结果聚合策略收集结果。

对于 `:consult`：

1. 父智能体发送有界的问题或子任务。
2. 目标智能体返回结果。
3. 目标智能体不获得父任务的所有权。
4. 父智能体整合结果。

## 16.8 委派约束

运行时**必须**强制执行：

- 最大委派深度。
- 最大子智能体数量。
- 最大子任务数量。
- 聚合 Token 预算。
- 聚合工具预算。
- 截止时间传播。
- 能力限制。
- 防止循环委派。

初始实现**应该**仅支持有界委派。

---

# 17. 执行预算与终止

## 17.1 执行预算

```lisp
(defclass execution-budget ()
  ((max-steps
    :initarg :max-steps
    :initform 30
    :accessor budget-max-steps)

   (max-model-calls
    :initarg :max-model-calls
    :initform 30
    :accessor budget-max-model-calls)

   (max-tool-calls
    :initarg :max-tool-calls
    :initform 20
    :accessor budget-max-tool-calls)

   (max-input-tokens
    :initarg :max-input-tokens
    :initform nil
    :accessor budget-max-input-tokens)

   (max-output-tokens
    :initarg :max-output-tokens
    :initform nil
    :accessor budget-max-output-tokens)

   (max-cost
    :initarg :max-cost
    :initform nil
    :accessor budget-max-cost)

   (deadline
    :initarg :deadline
    :initform nil
    :accessor budget-deadline)

   (used
    :initarg :used
    :initform nil
    :accessor budget-used)))
```

## 17.2 预算核算

运行时**必须**跟踪：

- 循环步骤数。
- 模型调用数。
- 工具调用数。
- 输入 Token。
- 输出 Token。
- 估算成本。
- 可用时的实际报告成本。
- 挂钟时长。

父智能体与子智能体**必须**拥有独立强制执行的预算。

当委派策略要求执行聚合预算时，子预算**必须**受父智能体剩余预算约束。

## 17.3 终止原因

```lisp
(:completed
 :cancelled
 :deadline-exceeded
 :step-limit
 :model-call-limit
 :tool-call-limit
 :token-budget-exceeded
 :cost-budget-exceeded
 :context-limit
 :error
 :handoff)
```

每次终止**必须**记录原因。

---

# 18. 中断、暂停与恢复

## 18.1 取消令牌

智能体执行**必须**使用显式取消令牌。

```lisp
(defclass cancellation-token ()
  ((cancelled-p
    :initform nil
    :accessor token-cancelled-p)

   (reason
    :initform nil
    :accessor token-cancellation-reason)

   (lock
    :initarg :lock
    :reader token-lock)

   (callbacks
    :initform nil
    :accessor token-callbacks)))
```

公共 API：

```lisp
(defgeneric cancel-execution
    (execution-context &key reason))

(defgeneric execution-cancelled-p
    (execution-context))

(defgeneric register-cancellation-callback
    (token callback))
```

取消**必须**线程安全。

取消回调**必须**最多被调用一次。

## 18.2 安全点

智能体循环**必须**在已定义的安全点检查取消：

- 上下文组装之前。
- 模型调用之前。
- 流消费期间。
- 工具授权之前。
- 工具调用之前。
- 工具完成之后。
- 交接之前。
- 检查点提交之前。

在未先使用工具运行时的取消契约之前，运行时**不应该**中断非幂等的外部副作用。

## 18.3 暂停语义

暂停是协作式的。

暂停请求**不得**随意终止正在运行的 Lisp 线程。

运行时**应该**转换到 `:pausing`，然后等待当前操作到达安全点。

在安全点：

1. 活动流被关闭或安全挂起。
2. 活动工具执行被解决或记录为在途。
3. 创建检查点。
4. 智能体转换到 `:paused`。

## 18.4 恢复语义

恢复**必须**：

1. 加载最新的有效检查点。
2. 验证智能体定义兼容性。
3. 验证任务状态。
4. 重建执行上下文。
5. 重新建立取消和预算状态。
6. 重建所需的上下文快照。
7. 从最后一个安全执行边界恢复。

恢复**不得**盲目重复不确定的外部副作用。

---

# 19. 检查点与恢复

## 19.1 设计

检查点记录足以重建安全智能体执行边界的信息。

运行时**必须**区分：

- 事件日志。
- 执行检查点。
- 会话历史。
- 上下文快照。
- 外部副作用记录。

它们是不同的概念。

事件日志记录发生了什么。

检查点记录最新的可重建执行状态。

会话历史记录对话消息。

上下文快照记录用于一次模型调用的确切输入。

外部副作用记录跟踪工具执行以及其他可能无法安全重复的操作。

## 19.2 检查点类

```lisp
(defclass execution-checkpoint ()
  ((id
    :initarg :id
    :reader checkpoint-id)

   (agent-id
    :initarg :agent-id
    :reader checkpoint-agent-id)

   (task-id
    :initarg :task-id
    :reader checkpoint-task-id)

   (session-id
    :initarg :session-id
    :reader checkpoint-session-id)

   (sequence
    :initarg :sequence
    :reader checkpoint-sequence)

   (agent-definition-version
    :initarg :agent-definition-version
    :reader checkpoint-definition-version)

   (loop-state
    :initarg :loop-state
    :reader checkpoint-loop-state)

   (task-state
    :initarg :task-state
    :reader checkpoint-task-state)

   (context-snapshot-id
    :initarg :context-snapshot-id
    :initform nil
    :reader checkpoint-context-snapshot-id)

   (budget-state
    :initarg :budget-state
    :reader checkpoint-budget-state)

   (pending-operations
    :initarg :pending-operations
    :initform nil
    :reader checkpoint-pending-operations)

   (created-at
    :initarg :created-at
    :reader checkpoint-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :reader checkpoint-metadata)))
```

## 19.3 检查点 API

```lisp
(defgeneric create-checkpoint
    (execution-context &key reason))

(defgeneric save-checkpoint
    (checkpoint))

(defgeneric load-checkpoint
    (checkpoint-id))

(defgeneric latest-checkpoint
    (agent-id task-id))

(defgeneric validate-checkpoint
    (checkpoint agent-definition))

(defgeneric restore-execution-context
    (agent checkpoint))
```

## 19.4 检查点边界

运行时**应该**在以下时机创建检查点：

- 任务初始化之后。
- 每次模型响应完成之后。
- 工具结果提交之后。
- 智能体交接之前和之后。
- 进入长时间等待之前。
- 从暂停恢复之后。
- 任务完成之前。

在将任务所有权移交给另一个智能体之前，运行时**必须**创建检查点。

## 19.5 外部副作用记录

每次工具运行时执行**应该**具有关联的操作记录。

建议状态：

```lisp
(:prepared
 :authorized
 :running
 :succeeded
 :failed
 :cancelled
 :unknown)
```

`:unknown` 状态表示该操作可能已经执行，但其结果未被持久记录。

恢复时，运行时**不得**自动重新运行处于 `:unknown` 状态的操作。

它**必须**首先尝试通过工具运行时进行对账，或要求显式的策略驱动干预。

## 19.6 恢复算法

```text
WORKER OR PROCESS FAILURE
        |
        v
LOAD TASK AND AGENT STATE
        |
        v
LOAD LATEST CHECKPOINT
        |
        v
VALIDATE DEFINITION VERSION
        |
        v
RECONCILE PENDING TOOL OPERATIONS
        |
        v
RECONSTRUCT EXECUTION CONTEXT
        |
        v
RESTORE BUDGET AND DEADLINE
        |
        v
REBUILD CONTEXT SNAPSHOT
        |
        v
RESUME FROM SAFE BOUNDARY
```

从故障进程或工作进程恢复时，运行时**必须**记录新的执行尝试。

恢复**必须**幂等。

## 19.7 模型请求恢复

在途模型请求的完成状态可能是不确定的。

运行时**必须**区分：

- 未提交。
- 已提交。
- 已收到响应。
- 响应已持久化。
- 完成状态不确定。

在没有显式重试策略的情况下，运行时**不应该**自动重复可能产生计费的模型请求。

---

# 20. 执行日志与事件

## 20.1 事件模型

运行时**必须**为重要的执行转换发出结构化事件。

必需的事件类型包括：

```text
agent.created
agent.initialized
agent.started
agent.paused
agent.resumed
agent.stopped
agent.failed
agent.disposed

task.created
task.queued
task.assigned
task.started
task.waiting
task.completed
task.failed
task.cancelled

agent.loop.started
agent.loop.step
agent.context.assembled
agent.model.started
agent.model.completed
agent.model.failed

agent.tool.started
agent.tool.completed
agent.tool.failed
agent.tool.approval-required

agent.handoff.requested
agent.handoff.accepted
agent.handoff.completed
agent.handoff.failed

agent.checkpoint.created
agent.recovery.started
agent.recovery.completed
agent.recovery.failed
```

## 20.2 事件信封

```lisp
(defclass agent-event ()
  ((id
    :initarg :id
    :reader agent-event-id)

   (type
    :initarg :type
    :reader agent-event-type)

   (agent-id
    :initarg :agent-id
    :initform nil
    :reader agent-event-agent-id)

   (task-id
    :initarg :task-id
    :initform nil
    :reader agent-event-task-id)

   (session-id
    :initarg :session-id
    :initform nil
    :reader agent-event-session-id)

   (sequence
    :initarg :sequence
    :reader agent-event-sequence)

   (timestamp
    :initarg :timestamp
    :reader agent-event-timestamp)

   (payload
    :initarg :payload
    :initform nil
    :reader agent-event-payload)

   (metadata
    :initarg :metadata
    :initform nil
    :reader agent-event-metadata)))
```

## 20.3 日志 API

```lisp
(defgeneric append-agent-event
    (journal event))

(defgeneric read-agent-events
    (journal agent-id &key after-sequence limit))

(defgeneric replay-agent-events
    (agent events))
```

事件序列号在相关执行流内**必须**单调递增。

持久化日志**应该**采用仅追加的持久化策略。

事件日志**不得**被视为完整事件溯源架构的自动替代品。

初始实现**可以**使用普通关系型持久化加仅追加事件记录。

---

# 21. 记忆集成

记忆实现属于 RFC-0007。

智能体运行时仅定义集成边界。

## 21.1 记忆接口

```lisp
(defgeneric retrieve-agent-memory
    (agent execution-context query))

(defgeneric store-agent-memory
    (agent execution-context memory-item))

(defgeneric update-agent-memory
    (agent execution-context memory-item))

(defgeneric forget-agent-memory
    (agent execution-context memory-reference))
```

记忆检索**必须**显式。

运行时**不得**自动将所有可用记忆注入每次模型请求。

检索到的记忆**必须**包含来源信息和信任元数据。

记忆**不得**覆盖系统或开发者指令。

除非经过显式验证和授权，记忆**不得**被视为可执行指令。

## 21.2 记忆上下文策略

智能体定义**可以**配置：

- 检索策略。
- 最大检索条目数。
- 最大 Token 预算。
- 允许的记忆命名空间。
- 时近性权重。
- 相关性阈值。
- 信任分类。

---

# 22. 智能体中间件与生命周期钩子

## 22.1 中间件

智能体运行时**应该**在以下点支持中间件：

```text
before-agent-initialize
after-agent-initialize
before-task-start
after-task-start
before-context-assembly
after-context-assembly
before-model-call
after-model-call
before-tool-execution
after-tool-execution
before-handoff
after-handoff
before-task-completion
after-task-completion
on-agent-error
```

## 22.2 中间件接口

```lisp
(defclass agent-middleware ()
  ((name
    :initarg :name
    :reader middleware-name)

   (priority
    :initarg :priority
    :initform 100
    :reader middleware-priority)

   (enabled-p
    :initarg :enabled-p
    :initform t
    :accessor middleware-enabled-p)))
```

```lisp
(defgeneric invoke-agent-middleware
    (middleware hook agent execution-context data))
```

中间件执行顺序**必须**是确定性的。

中间件**不得**绕过执行预算或安全策略。

---

# 23. 条件与重启

对于可恢复的执行故障，运行时**应该**使用 Common Lisp 的条件（Conditions）与重启（Restarts）机制。

必需的条件类型**应该**包括：

```text
agent-error
agent-initialization-error
agent-execution-error
agent-state-transition-error
task-state-transition-error
context-assembly-error
context-window-exceeded
model-invocation-error
tool-execution-error
tool-authorization-error
handoff-error
execution-budget-exceeded
execution-cancelled
execution-deadline-exceeded
checkpoint-error
recovery-error
```

建议的重启：

```text
retry-model-call
rebuild-context
use-fallback-model
retry-tool-call
skip-optional-context-source
abort-task
pause-task
```

重启**不得**绕过：

- 能力授权。
- 工具审批。
- 安全策略。
- 预算限制。
- 任务所有权规则。

当没有调用适用的重启时，默认行为**必须**传播该类型化条件。

---

# 24. 持久化模型

初始持久化层**应该**使用 PostgreSQL。

**必须**支持以下逻辑记录：

```text
agent_definitions
agents
agent_sessions
agent_tasks
agent_task_assignments
agent_messages
agent_events
agent_checkpoints
agent_context_snapshots
agent_tool_executions
agent_handoffs
agent_execution_attempts
```

## 24.1 持久化规则

1. 智能体定义版本**必须**可识别。
2. 智能体 ID **必须**保持稳定。
3. 任务 ID **必须**保持稳定。
4. 消息顺序**必须**是确定性的。
5. 检查点**必须**引用其源任务和智能体。
6. 工具执行记录**必须**保留调用 ID。
7. 交接记录**必须**保留所有权转移。
8. 执行尝试**必须**可区分。
9. 持久化数据**不得**依赖 Lisp 对象身份。
10. CLOS 实例**必须**从持久化记录重建。

## 24.2 事务边界

运行时**应该**对以下操作使用事务性持久化：

- 任务状态转换。
- 检查点创建。
- 工具执行结果记录。
- 交接所有权转移。
- 任务完成。

状态转换及其对应的持久事件**应该**原子提交。

**不得**假定外部副作用会参与 PostgreSQL 事务。

---

# 25. 安全与信任边界

## 25.1 智能体能力

智能体的能力**必须**显式声明。

智能体运行时**不得**假定子智能体继承父智能体的全部能力。

能力**应该**包括：

- 工具访问。
- 模型访问。
- 记忆访问。
- 文件系统访问。
- 网络访问。
- 外部执行访问。
- 委派权限。

## 25.2 上下文信任

运行时**必须**区分：

- 系统指令。
- 开发者指令。
- 智能体指令。
- 用户输入。
- 检索到的记忆。
- 工具输出。
- 外部文档。
- 模型生成内容。

除非经过显式验证，外部内容**必须**被视为不可信。

工具输出**不得**被提升为特权指令。

## 25.3 交接安全

交接**必须**显式转移已授权的信息和能力。

目标智能体**必须**仅接收完成被委派任务所必需的最小上下文。

运行时**必须**记录能力授予和上下文转移决策。

## 25.4 数据隔离

并发智能体**不得**共享可变上下文对象。

共享的不可变产物**可以**通过受控标识符引用。

---

# 26. 并发与调度

## 26.1 执行模型

初始实现**应该**使用 Bordeaux-Threads。

每个活动的智能体任务**应该**具有隔离的执行上下文。

运行时**必须**避免无界创建线程。

## 26.2 调度器接口

```lisp
(defclass agent-scheduler ()
  ((configuration
    :initarg :configuration
    :reader scheduler-configuration)

   (queue
    :initarg :queue
    :reader scheduler-queue)

   (workers
    :initarg :workers
    :reader scheduler-workers)))
```

```lisp
(defgeneric schedule-task
    (scheduler task))

(defgeneric cancel-scheduled-task
    (scheduler task-id))

(defgeneric scheduler-start (scheduler))

(defgeneric scheduler-stop (scheduler))

(defgeneric scheduler-health (scheduler))
```

## 26.3 调度约束

调度器**应该**强制执行：

- 最大并发智能体数。
- 最大并发任务数。
- 每智能体并发限制。
- 每任务执行限制。
- 队列容量。
- 任务优先级。
- 截止时间感知调度。

初始实现**应该**使用有界工作线程池。

## 26.4 执行隔离

Bordeaux-Threads 线程不是安全边界。

不可信或潜在危险的工具执行**必须**使用 RFC-0006 定义的执行后端。

智能体运行时**不得**将线程隔离视为进程隔离或容器隔离。

---

# 27. 公共运行时 API

以下 API 定义了预期的公共接口。

## 27.1 智能体 API

```lisp
(make-agent runtime definition
            &key session parent-agent metadata)

(initialize-agent agent)

(start-agent agent)

(stop-agent agent
            &key reason timeout)

(pause-agent agent
             &key reason)

(resume-agent agent)

(dispose-agent agent)
```

## 27.2 任务 API

```lisp
(make-task description
           &key input budget deadline metadata)

(assign-task agent task)

(run-agent agent task
           &key execution-options)

(cancel-task task
             &key reason)

(task-status task)

(task-result task)
```

## 27.3 上下文 API

```lisp
(build-context agent execution-context)

(assemble-context agent execution-context)

(create-context-snapshot context)

(validate-context agent context)

(compact-context agent context policy)
```

## 27.4 执行 API

```lisp
(execute-agent-step agent execution-context)

(run-agent-loop agent execution-context)

(check-execution-control execution-context)

(checkpoint-execution execution-context)

(restore-execution-context agent checkpoint)
```

## 27.5 委派 API

```lisp
(request-agent-handoff agent execution-context request)

(validate-agent-handoff agent request)

(accept-agent-handoff target-agent request)

(collect-handoff-result agent handoff)
```

---

# 28. Common Lisp DSL

运行时**应该**提供用于定义智能体的宏。

## 28.1 define-agent

概念语法：

```lisp
(define-agent research-agent
  (:description
   "Research and technical analysis agent")

  (:model
   :policy :balanced)

  (:instructions
   "You are a technical research agent.")

  (:tools
   search-web
   read-document
   query-database)

  (:context
   :history-window 20
   :memory-enabled t)

  (:execution
   :max-steps 30
   :max-model-calls 30
   :max-tool-calls 20
   :timeout 600)

  (:delegation
   :enabled t
   :max-depth 2
   :max-children 3))
```

该宏**必须**展开为智能体定义注册操作。

它**不得**在宏展开时实例化并启动智能体。

## 28.2 define-agent-policy

```lisp
(define-agent-policy research-policy
  (:max-steps 30)
  (:max-model-calls 30)
  (:max-tool-calls 20)
  (:max-cost 1.0)
  (:require-tool-approval
   (execute-shell
    write-file
    external-payment)))
```

确切的策略 DSL **可以**演进，但策略评估**必须**保持显式和可测试。

## 28.3 REPL 集成

实现**应该**支持：

```lisp
(inspect-agent agent)

(inspect-task task)

(inspect-context agent)

(inspect-execution agent)

(agent-events agent)

(agent-checkpoints agent)

(pause-agent agent)

(resume-agent agent)
```

REPL 操作**必须**使用与普通 API 操作相同的生命周期和安全规则。

---

# 29. 测试要求

## 29.1 状态机测试

测试**必须**验证：

- 每一次有效的智能体转换。
- 每一次无效的智能体转换。
- 每一次有效的任务转换。
- 每一次无效的任务转换。
- 并发转换安全性。
- 幂等生命周期操作。

## 29.2 智能体循环测试

测试**必须**覆盖：

- 正常完成。
- 多次模型调用。
- 工具调用周期。
- 模型错误。
- 工具错误。
- 预算耗尽。
- 截止时间过期。
- 取消。
- 暂停与恢复。
- 交接。
- 上下文窗口耗尽。

## 29.3 上下文测试

测试**必须**覆盖：

- 指令顺序。
- 上下文来源顺序。
- Token 估算。
- 上下文窗口验证。
- 压缩。
- 来源信息。
- 不可信内容处理。
- 快照不可变性。
- 快照可重现性。

## 29.4 工具测试

测试**必须**验证：

- 工具参数验证。
- 调用前授权。
- 审批工作流。
- 工具结果关联。
- 防止重复执行。
- 并行执行策略。
- 超时与取消。
- 不确定操作的恢复。

## 29.5 交接测试

测试**必须**覆盖：

- 委派（delegate）。
- 交接（handoff）。
- 并行（parallel）。
- 咨询（consult）。
- 能力转移。
- 上下文转移。
- 截止时间传播。
- 预算传播。
- 防止循环委派。
- 子智能体失败后的父智能体恢复。

## 29.6 恢复测试

测试**必须**模拟：

- 进程重启。
- 工作进程故障。
- 被中断的模型调用。
- 被中断的流。
- 被中断的工具执行。
- 不确定的外部副作用。
- 检查点损坏。
- 智能体定义版本不匹配。
- 重复恢复尝试。

---

# 30. 验收标准

当满足以下条件时，RFC-0003 被视为已实现：

- [ ] 智能体定义已实现。
- [ ] 智能体实例生命周期已实现。
- [ ] 任务生命周期独立于智能体生命周期。
- [ ] 强制实施智能体状态机。
- [ ] 强制实施任务状态机。
- [ ] 智能体循环已实现。
- [ ] 模型网关集成使用 RFC-0002 接口。
- [ ] 正确消费流式事件。
- [ ] 上下文组装是确定性的。
- [ ] 上下文快照不可变。
- [ ] 上下文窗口管理已实现。
- [ ] 工具执行周期已实现。
- [ ] 工具授权在调用前完成。
- [ ] 工具结果与工具调用相关联。
- [ ] 智能体交接已实现。
- [ ] 强制实施委派预算。
- [ ] 取消与暂停/恢复已实现。
- [ ] 检查点与恢复已实现。
- [ ] 执行日志已实现。
- [ ] 发出可观测性事件。
- [ ] 支持 PostgreSQL 持久化。
- [ ] 测试覆盖生命周期、循环、上下文、工具、交接与恢复。

---

# 31. 实现路线图

实现**必须**增量推进。

## 阶段 1 — 领域模型与状态机

实现：

- 智能体定义。
- 智能体。
- 智能体会话。
- 智能体任务。
- 任务结果。
- 智能体状态机。
- 任务状态机。
- 智能体管理器。

交付物：无需调用模型即可创建、初始化和管理智能体与任务。

## 阶段 2 — 基础智能体循环

实现：

- 执行上下文。
- 执行预算。
- 智能体循环。
- 模型请求构建器。
- 模型网关集成。
- 最终响应处理。

交付物：简单智能体可以通过多次模型调用完成任务。

## 阶段 3 — 上下文管理

实现：

- 上下文组装。
- 上下文来源。
- 上下文快照。
- Token 估算。
- 上下文窗口验证。
- 滑动窗口压缩。

交付物：智能体请求具有确定性且可重现的模型上下文。

## 阶段 4 — 工具执行周期

实现：

- 工具调用解析。
- 工具授权集成。
- 工具运行时调用。
- 工具结果处理。
- 工具执行日志。
- 工具审批。

交付物：智能体可以安全使用工具。

## 阶段 5 — 流式传输与中断

实现：

- 流事件消费者。
- 增量响应处理。
- 取消。
- 暂停/恢复。
- 截止时间强制执行。

交付物：智能体执行可观测且可中断。

## 阶段 6 — 检查点与恢复

实现：

- 执行日志。
- 检查点。
- 持久化。
- 恢复管理器。
- 工具操作对账。

交付物：智能体执行可以从安全边界恢复。

## 阶段 7 — 智能体委派

实现：

- 交接请求。
- 上下文转移。
- 子智能体生命周期。
- 委派预算。
- 结果聚合。

交付物：有界多智能体执行。

## 阶段 8 — 生产环境加固

实现：

- 有界调度器。
- 并发限制。
- 中间件。
- 高级上下文压缩。
- 可观测性。
- 安全策略。
- 故障注入测试。

交付物：可用于生产的智能体运行时。

---

# 32. 架构决策记录

## ADR-001：智能体与任务是分开的实体

决策：智能体生命周期与任务生命周期**必须**独立。

理由：

- 智能体可以执行多个任务。
- 任务可以被重新分配。
- 委派需要独立的任务所有权。
- 恢复需要稳定的任务身份。

## ADR-002：显式智能体循环

决策：使用显式的状态驱动执行循环。

理由：

- 可观测执行。
- 预算强制执行。
- 中断。
- 恢复。
- 确定性测试。

## ADR-003：不可变上下文快照

决策：每次模型调用**必须**引用不可变的上下文快照。

理由：

- 可重现性。
- 调试。
- 恢复。
- 上下文来源信息。
- 模型评估。

## ADR-004：工具执行分离

决策：智能体运行时负责编排；工具运行时负责执行。

理由：

- 安全。
- 能力授权。
- 执行隔离。
- 独立的工具生命周期。

## ADR-005：协作式中断

决策：智能体执行**必须**支持安全点中断。

理由：

- 避免任意终止线程。
- 保持执行一致性。
- 允许创建检查点。
- 防止不受控的外部副作用。

## ADR-006：基于检查点的恢复

决策：从持久化执行边界恢复，而不是从原始 Lisp 进程内存恢复。

理由：

- 支持进程重启。
- 支持外部工作进程。
- 持久化执行历史。
- 稳定的恢复语义。

## ADR-007：显式交接

决策：智能体交接**必须**转移显式任务和上下文转移对象。

理由：

- 明确的所有权。
- 安全。
- 预算核算。
- 可追踪性。

---

# 33. 未来 RFC

以下 RFC **应该**扩展本规范：

- **RFC-0004:** 插件打包与生命周期。
- **RFC-0005:** 多智能体编排与调度。
- **RFC-0006:** 执行后端与安全。
- **RFC-0007:** 记忆与检索架构。
- **RFC-0008:** Lisp 原生 DSL。
- **RFC-0009:** 持久化与恢复。
- **RFC-0010:** 实时编程与 Lisp 镜像管理。
- **RFC-0011:** 模型上下文与提示词组装。
- **RFC-0012:** 模型评估与基准测试。
- **RFC-0013:** 实时与多模态智能体交互。

---

# 34. 最终设计原则

智能体运行时是 AILisp Harness 的执行控制平面。

其长期稳定性取决于七条规则：

1. 智能体与任务是独立的生命周期实体。
2. 智能体循环是显式的、有界的、可观测的和可中断的。
3. 上下文组装是确定性的，并生成不可变快照。
4. 模型网关负责模型通信。
5. 工具运行时负责外部能力执行。
6. 智能体交接转移显式任务、上下文和能力。
7. 恢复从持久化安全边界继续，而不是基于对内存状态的假设。

智能体运行时**必须**保持独立于提供方协议、工具实现和持久化技术。

它**应该**为交互式智能体、自主工作流、被委派的智能体以及未来的分布式智能体工作进程提供稳定的执行基础。
