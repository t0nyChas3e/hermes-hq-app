import {strict as assert} from 'node:assert'
import test from 'node:test'
import type {CanonicalSnapshot} from '../vendor/hermes/gateway-contract.generated'
import type {GatewayClient} from '../vendor/hermes/node/gateway-client'
import {createOwnedChat} from '../electron/ownedChat'
import {taskChats} from '../electron/taskChat'
import {normalizeTask,normalizeTaskList,taskRequest} from '../src/shared/tasks'
import {allowsRead} from '../src/shared/readOnly'

const request={profile:'jasper',id:'task-718',bot:'atlas',rev:3}
const task=normalizeTask({id:request.id,rev:request.rev,who:'together',bot:'atlas',title:'Choose the proof',notes:'The short edition.'})
const hidden={title:'Task: Choose the proof · task-7',request_id:'req1',hidden:true,follow_profile_config:true} as const
const empty={
  session_id:'fresh',stored_session_id:'fresh',message_count:0,revision:4,execution_generation:5,
  messages:[], running:false,info:{profile_name:'atlas',title:null}
} as unknown as CanonicalSnapshot
const confirmation={...empty,revision:5,info:{...empty.info,title:hidden.title}}
const receipt={session_id:'fresh',operation:'sidebar',hidden:true,title:hidden.title,revision:5}
const unavailable='gateway does not support these session options: hidden'

function gateway(results:unknown[]) {
  const calls:{method:string;params:Record<string,unknown>}[]=[]
  const client={
    async request(method:string,params:Record<string,unknown>) {
      calls.push({method,params})
      const result=results.shift()
      if (result instanceof Error) throw result
      return result
    },
  } as unknown as Pick<GatewayClient,'request'>
  return {calls,create:(check=()=>{})=>createOwnedChat(client,'atlas',hidden,check)}
}

test('the installed gateway path saves the hidden flag and task or group title atomically before attachment',async()=>{
  const {calls,create}=gateway([Error(unavailable),empty,receipt,confirmation])
  assert.deepEqual(await create(),confirmation)
  assert.deepEqual(calls.map(c=>c.method),['session.create','session.create','session.mutate','session.resume'])
  assert.deepEqual(calls[1].params,{follow_profile_config:true,request_id:'req1'})
  assert.deepEqual(calls[2].params.payload,{title:hidden.title,hidden:true})
  assert.equal(calls[2].params.expected_revision,4)
  assert.equal(calls[2].params.expected_generation,5)
  assert.equal(calls[3].params.omit_messages,true)
  const direct=gateway([confirmation])
  assert.deepEqual(await direct.create(),confirmation)
  assert.equal(direct.calls.length,1)
})

test('lost create receipts, populated sessions and mismatched metadata cannot start a task or room turn',async()=>{
  for (const problem of ['connection lost','deadline exceeded','gateway does not support these session options: hidden, title']) {
    const probe=gateway([Error(problem)])
    await assert.rejects(probe.create())
    assert.equal(probe.calls.length,1)
  }
  for(const result of [{message_count:1},{running:true},{messages:[{role:'user'}]},{pending:[{}]},
    {info:{title:'Main chat'}},{info:{profile_name:'someone-else'}},{info:{archived:true}},{info:{hidden:false}}]) {
    await assert.rejects(gateway([{...confirmation,...result}]).create(),/confirmed/)
  }
  for(const wrong of [{hidden:false},{revision:null},{session_id:'other'},{title:'Another task'}])
    await assert.rejects(gateway([Error(unavailable),empty,{...receipt,...wrong},confirmation]).create(),/confirmed/)
  for(const wrong of [{session_id:'other'},{revision:6},{execution_generation:6},{info:{title:'Renamed'}}])
    await assert.rejects(gateway([Error(unavailable),empty,receipt,{...confirmation,...wrong}]).create(),/confirmed/)
  const beforeBind=gateway([Error(unavailable),empty,receipt,confirmation])
  let stage=0
  await assert.rejects(beforeBind.create(()=>{if(++stage===2)throw Error('account switched')}),/switched/)
  assert.equal(beforeBind.calls.length,2)
})

test('task links stay bound to one assignment, fail closed on a gateway switch and cannot be written in read-only mode',async()=>{
  assert(!allowsRead('taskChat',request))
  let owner='one'
  const linked={...task,rev:4,chat:{profile:'atlas',session_id:'fresh'}}
  const service={
    owner:()=>owner,
    list:async()=>normalizeTaskList({tasks:[task],rev:4}),
    create:async()=>confirmation,
    link:async()=>linked,
  }
  assert.deepEqual(await taskChats(service)(request),linked)
  for(const invalid of [{bot:'jasper'},{rev:4},{id:'different'},{rev:-1}])
    await assert.rejects(taskChats({...service,create:async()=>assert.fail('No create')})({...request,...invalid}),/changed/)
  for(const result of [{tasks:[{...task,status:'done'}]},{tasks:[task,task]},{tasks:[task],settings:{enabled:false}}])
    await assert.rejects(taskChats({...service,list:async()=>normalizeTaskList({rev:4,...result})})(request),/changed/)
  await assert.rejects(taskChats({...service,create:async()=>{owner='two';return confirmation},
    link:async()=>assert.fail('No write after switching owners')})(request),/changed/)
  await assert.rejects(taskChats({...service,link:async()=>({...linked,chat:{profile:'other',session_id:'fresh'}})})(request),/changed/)
  assert.equal(normalizeTask({...linked,bot:'different'}).chat,undefined)
  assert.equal(normalizeTask({...linked,who:'me',bot:null}).chat?.session_id,'fresh')
  assert.equal(normalizeTask(linked).chat?.session_id,'fresh')
})

test('task chat requests keep visible notes and step assignments in the editable request',()=>{
  const request=taskRequest({...task,steps:[{id:'a',title:'Write notes',who:'me',done:true},{id:'b',title:'Review proof',who:'bot',done:false}]})
  assert.match(request,/ask me which parts/)
  assert.match(request,/The short edition\./)
  assert.match(request,/\[x\] Write notes \(me\)\n- \[ \] Review proof \(you\)/)
  assert.match(request,/\(Task id task-718\)$/)
  assert.match(taskRequest({...task,who:'bot'}),/^Please start on this now/)
})

test('a task chat starts in a folder only when it is the folder of the project the task’s list is linked to',async()=>{
  const folder='/work/studio'
  const filed={...task,rev:4,section:'studio'}
  const linked={...filed,rev:4,chat:{profile:'atlas',session_id:'fresh'}}
  const lists=(project?:{key:string;label:string})=>async()=>normalizeTaskList({
    rev:4,tasks:[filed],sections:[{id:'studio',name:'Studio',...(project?{project}:{})},{id:'other',name:'Other',project:{key:'/work/other',label:'Other'}}],
  })
  const made:Record<string,unknown>[]=[]
  const service=(list:ReturnType<typeof lists>)=>({
    owner:()=> 'one',
    list,
    create:async(_bot:string,params:Record<string,unknown>)=>{made.push(params);return confirmation},
    link:async()=>linked,
  })
  const ask={...request,rev:4,cwd:folder}
  assert.deepEqual(await taskChats(service(lists({key:folder,label:'Studio'})))(ask),linked)
  assert.equal(made[0].cwd,folder)
  // The same request without a folder still works and sends none.
  await taskChats(service(lists({key:folder,label:'Studio'})))({...request,rev:4})
  assert.equal('cwd' in made[1],false)
  const refuse=async(list:ReturnType<typeof lists>,body:object)=>{
    const before=made.length
    await assert.rejects(taskChats(service(list))({...ask,...body} as never),/linked to that project|changed/)
    assert.equal(made.length,before,'nothing is created for a refused folder')
  }
  await refuse(lists({key:folder,label:'Studio'}),{cwd:'/work/other'})          // another project's folder
  await refuse(lists({key:folder,label:'Studio'}),{cwd:'/'})                    // any folder
  await refuse(lists({key:folder,label:'Studio'}),{cwd:''})
  await refuse(lists({key:folder,label:'Studio'}),{cwd:42})
  await refuse(lists(),{})                                                      // list has no project
  await refuse(lists({key:'id:atlas/p1',label:'Notes'}),{cwd:'id:atlas/p1'})    // project without a folder
  await assert.rejects(taskChats({...service(lists()),list:async()=>normalizeTaskList({rev:4,tasks:[{...filed,section:null}],sections:[]})})(ask),/linked to that project/)
})

test('a personal task may open with the project’s Bot only in the folder its list is linked to',async()=>{
  const personal={id:'t1',rev:4,title:'Print the plans',status:'open',who:'me',section:'design'}
  const list=(project?:{key:string;label:string})=>async()=>normalizeTaskList({rev:4,tasks:[personal],sections:[{id:'design',name:'Design',...(project?{project}:{})}]})
  const service={owner:()=>'one',list:list({key:'/work/Design',label:'Design'}),create:async()=>({...confirmation,info:{...confirmation.info,title:'Task: Print the plans · t1'}}),
    link:async()=>({...task,id:'t1',who:'me' as const,bot:null,chat:{profile:'atlas',session_id:'fresh'}})}
  const ask={profile:'jasper',id:'t1',rev:4,bot:'atlas'}
  await assert.rejects(taskChats(service)(ask),/changed/)
  await assert.rejects(taskChats(service)({...ask,cwd:'/elsewhere'}),/not linked/)
  await assert.rejects(taskChats({...service,list:list()})({...ask,cwd:'/work/Design'}),/not linked/)
  assert.equal((await taskChats(service)({...ask,cwd:'/work/Design'})).chat?.profile,'atlas')
})
