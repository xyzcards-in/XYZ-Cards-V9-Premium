import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeaders } from '../_shared/cors.ts';

const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...corsHeaders,'Content-Type':'application/json'}});
Deno.serve(async(req)=>{
 if(req.method==='OPTIONS') return new Response('ok',{headers:corsHeaders});
 if(req.method!=='POST') return reply({error:'Method not allowed'},405);
 try{
  const {restaurant_id,qr_token,table_number,customer_name,items,payment_method='pay_at_counter'}=await req.json();
  if(!restaurant_id||(!String(qr_token||'').trim()&&!String(table_number||'').trim())||!String(customer_name||'').trim()||!Array.isArray(items)||!items.length) throw new Error('Please provide your name, table number and at least one menu item.');
  if(payment_method!=='pay_at_counter') throw new Error('Only Pay at Counter is supported.');
  if(items.length>40) throw new Error('Too many different items in one order.');
  const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const {data:restaurant,error:restaurantError}=await db.from('restaurants').select('id,status').eq('id',restaurant_id).single();
  if(restaurantError||!restaurant||restaurant.status!=='active') throw new Error('This restaurant is not accepting orders.');
  let resolvedTable=String(table_number||'').trim();
  if(qr_token){const {data:table,error:tableError}=await db.from('restaurant_tables').select('table_number').eq('qr_token',String(qr_token)).eq('restaurant_id',restaurant_id).eq('is_active',true).single();if(tableError||!table)throw new Error('This table QR is unlinked or inactive. Please ask the restaurant for a valid QR.');resolvedTable=table.table_number;}
  else {const {data:table}=await db.from('restaurant_tables').select('id').eq('restaurant_id',restaurant_id).eq('table_number',resolvedTable).eq('is_active',true).maybeSingle();if(!table)throw new Error('This table QR is unlinked or inactive.');}
  const ids=[...new Set(items.map((x:any)=>String(x.menu_item_id||'')))];
  if(ids.some(x=>!x)) throw new Error('Invalid menu item.');
  const {data:rows,error}=await db.from('menu_items').select('id,name,price,restaurant_id,available,is_hidden').in('id',ids).eq('restaurant_id',restaurant_id).eq('available',true).eq('is_hidden',false);
  if(error) throw error;
  if(!rows||rows.length!==ids.length) throw new Error('One or more items are no longer available. Refresh the menu.');
  const byId=new Map(rows.map((r:any)=>[r.id,r])); let total=0; const lines:any[]=[];
  for(const item of items){
   const row:any=byId.get(item.menu_item_id); const qty=Number(item.quantity);
   if(!row||!Number.isInteger(qty)||qty<1||qty>30) throw new Error('Invalid item quantity.');
   const line=Number(row.price)*qty; total+=line;
   lines.push({menu_item_id:row.id,item_name:row.name,unit_price:row.price,quantity:qty,line_total:line});
  }
  const orderNo=`XYZ-${crypto.randomUUID().slice(0,8).toUpperCase()}`;
  const {data:order,error:orderErr}=await db.from('orders').insert({
   restaurant_id,order_number:orderNo,customer_name:String(customer_name).trim().slice(0,80),
   table_number:resolvedTable.slice(0,20),total,status:'pending',payment_method:'pay_at_counter'
  }).select('id,order_number,total').single();
  if(orderErr) throw orderErr;
  const {error:lineErr}=await db.from('order_items').insert(lines.map(x=>({...x,order_id:order.id})));
  if(lineErr){await db.from('orders').delete().eq('id',order.id);throw lineErr;}
  return reply({ok:true,order_number:order.order_number,total:order.total,payment_method:'pay_at_counter'});
 }catch(e){return reply({error:e instanceof Error?e.message:'Unable to place order'},400);}
});
