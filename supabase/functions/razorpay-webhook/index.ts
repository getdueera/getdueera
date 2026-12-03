import { createClient } from "npm:@supabase/supabase-js@2";
function response(data: unknown,status=200){return new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json"}})}
function adminKey(){const map=Deno.env.get("SUPABASE_SECRET_KEYS");if(map){try{const parsed=JSON.parse(map);if(parsed.default)return parsed.default}catch{}}return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||""}
async function hmacHex(secret:string,message:string){const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);const sig=await crypto.subtle.sign("HMAC",key,new TextEncoder().encode(message));return Array.from(new Uint8Array(sig)).map(b=>b.toString(16).padStart(2,"0")).join("")}
function safeEqual(a:string,b:string){if(a.length!==b.length)return false;let d=0;for(let i=0;i<a.length;i++)d|=a.charCodeAt(i)^b.charCodeAt(i);return d===0}
Deno.serve(async(req)=>{
 if(req.method!=="POST")return response({error:"Method not allowed"},405);
 try{
  const secret=Deno.env.get("RAZORPAY_WEBHOOK_SECRET")||"",key=adminKey(),url=Deno.env.get("SUPABASE_URL")||"";if(!secret||!key||!url)return response({error:"Webhook is not configured"},503);
  const raw=await req.text(),signature=req.headers.get("x-razorpay-signature")||"";const expected=await hmacHex(secret,raw);if(!signature||!safeEqual(expected,signature.toLowerCase()))return response({error:"Invalid webhook signature"},400);
  const event=JSON.parse(raw),admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
  if(event.event==="payment.captured"){
   const p=event.payload?.payment?.entity;if(!p?.order_id||!p?.id)return response({error:"Malformed captured payment"},400);
   const {data:o,error}=await admin.from("razorpay_orders").select("amount_paise,currency,status").eq("razorpay_order_id",p.order_id).maybeSingle();
   if(error||!o)return response({error:"Order not found"},404);
   if(Number(p.amount)!==Number(o.amount_paise)||p.currency!==o.currency)return response({error:"Payment amount mismatch"},400);
   if(o.status!=="paid"){const {error:completeError}=await admin.rpc("complete_razorpay_order",{p_razorpay_order_id:p.order_id,p_payment_id:p.id});if(completeError){console.error("Webhook completion failed",completeError.code||"database_error");return response({error:"Activation pending"},500)}}
  }else if(event.event==="payment.failed"){
   const p=event.payload?.payment?.entity;if(p?.order_id){await admin.from("razorpay_orders").update({status:"failed",updated_at:new Date().toISOString()}).eq("razorpay_order_id",p.order_id).neq("status","paid");}
  }
  return response({received:true});
 }catch(error){console.error("razorpay-webhook failed",error instanceof Error?error.message:"unknown");return response({error:"Webhook processing failed"},500)}
});
