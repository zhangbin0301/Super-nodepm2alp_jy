#!/bin/bash

export V_PORT=${V_PORT:-'8080'}
export CFPORT=${CFPORT:-'443'}
export FILE_PATH=${FILE_PATH:-'/tmp'}
export UUID=${UUID:-'7160b696-dd5e-42e3-a024-145e92cec916'}
export VLPATH=${VLPATH:-'startvl'}
export CF_IP=${CF_IP:-'ip.sb'}
export OPENSERVER=${OPENSERVER:-'1'}
export OPENUSCF=${OPENUSCF:-'0'}
export NVERSION=${NVERSION:-'V1'}
export NPORT=${NPORT:-'443'}
export MYIP_URL=${MYIP_URL:-""}

if [ ! -d "$FILE_PATH" ]; then
  mkdir -p "${FILE_PATH}"
fi

# Download Files
download_program() {
  local program_name="$1"
  local default_url="$2"
  local x64_url="$3"

  local download_url
  case "$(uname -m)" in
    x86_64|amd64|x64)
      download_url="${x64_url}"
      ;;
    *)
      download_url="${default_url}"
      ;;
  esac

  if [ ! -f "${program_name}" ]; then
    if [ -n "${download_url}" ]; then
      echo "Downloading ${program_name}..." > /dev/null
      if command -v curl &> /dev/null; then
        curl -sSL "${download_url}" -o "${program_name}"
      elif command -v wget &> /dev/null; then
        wget -qO "${program_name}" "${download_url}"
      fi
      echo "Downloaded ${program_name}" > /dev/null
    else
      echo "Skipping download for ${program_name}" > /dev/null
    fi
  else
    echo "${program_name} already exists, skipping download" > /dev/null
  fi
}

initialize_downloads() {
  if [ -n "${NSERVER}" ] && [ -n "${NKEY}" ]; then
    case "${NVERSION}" in
      "V0" )
        download_program "${FILE_PATH}/npm" "https://github.com/kahunama/myfile/releases/download/main/nezha-agent_arm" "https://github.com/kahunama/myfile/releases/download/main/nezha-agent"
        ;;
      "V1" )
        download_program "${FILE_PATH}/npm" "https://github.com/mytcgd/myfiles/releases/download/main/nezha-agentv1_arm" "https://github.com/mytcgd/myfiles/releases/download/main/nezha-agentv1"
        ;;
    esac
    sleep 3
    chmod +x ${FILE_PATH}/npm
  fi

  download_program "${FILE_PATH}/web" "https://github.com/mytcgd/myfiles/releases/download/main/xray_arm" "https://github.com/mytcgd/myfiles/releases/download/main/xray"
  sleep 3
  chmod +x ${FILE_PATH}/web

  if [ "${OPENSERVER}" -eq 1 ]; then
    download_program "${FILE_PATH}/server" "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64" "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64"
    sleep 3
    chmod +x ${FILE_PATH}/server
  fi
}

# my_config
my_config() {
  generate_config() {
  cat > ${FILE_PATH}/out.json << EOF
{
    "log": {
        "access": "/dev/null",
        "error": "/dev/null",
        "loglevel": "none"
    },
    "dns": {
        "servers": [
            "https+local://8.8.8.8/dns-query"
        ]
    },
    "inbounds": [
        {
            "port": ${V_PORT},
            "listen": "::",
            "protocol": "vless",
            "settings": {
                "clients": [
                    {
                        "id": "${UUID}",
                        "level": 0
                    }
                ],
                "decryption": "none"
            },
            "streamSettings": {
                "network": "ws",
                "security": "none",
                "wsSettings": {
                    "path": "/${VLPATH}"
                }
            },
            "sniffing": {
                "enabled": true,
                "destOverride": [
                    "http",
                    "tls",
                    "quic"
                ],
                "metadataOnly": false
            }
        }
    ],
    "outbounds": [
        {
            "tag": "direct",
            "protocol": "freedom"
        },
        {
            "tag": "block",
            "protocol": "blackhole"
        }
    ]
}
EOF
  }

  v_type() {
    if [ -e "${FILE_PATH}/server" ] && [ -z "${V_AUTH}" ] && [ -z "${V_DOMAIN}" ]; then
      echo "V_AUTH or V_DOMAIN is empty, use Quick Tunnels" > /dev/null
      return
    fi

    if [ -e "${FILE_PATH}/server" ] && [ -n "$(echo "${V_AUTH}" | grep TunnelSecret)" ]; then
      echo ${V_AUTH} > ${FILE_PATH}/tunnel.json
      cat > ${FILE_PATH}/tunnel.yml << EOF
tunnel=$(echo "${V_AUTH}" | cut -d\" -f12)
credentials-file: ${FILE_PATH}/tunnel.json
protocol: http2

ingress:
  - hostname: ${V_DOMAIN}
    service: http://localhost: ${V_PORT}
    originRequest:
      noTLSVerify: true
  - service: http_status:404
EOF
    else
      echo "V_AUTH Mismatch TunnelSecret" > /dev/null
    fi
  }

  args() {
    case "$OPENUSCF" in
      "0" )
        if [ ${OPENSERVER} -eq 1 ] && [ -e "${FILE_PATH}/server" ]; then
          if [ -n "$(echo "$V_AUTH" | grep '^[A-Z0-9a-z=]\{120,250\}$')" ]; then
            args="tunnel --edge-ip-version auto --no-autoupdate --protocol http2 run --token ${V_AUTH}"
          elif [ -n "$(echo "$V_AUTH" | grep TunnelSecret)" ]; then
            args="tunnel --edge-ip-version auto --config ${FILE_PATH}/tunnel.yml run"
          else
            args="tunnel --edge-ip-version auto --no-autoupdate --protocol http2 --logfile ${FILE_PATH}/boot.log --loglevel info --url http://localhost:${V_PORT}"
          fi
        fi
        ;;
      "1" )
        if [ ${OPENSERVER} -eq 1 ] && [ -e "${FILE_PATH}/server" ]; then
          if [ -n "$(echo "$V_AUTH" | grep '^[A-Z0-9a-z=]\{120,250\}$')" ]; then
            args="tunnel --region us --edge-ip-version auto --no-autoupdate --protocol http2 run --token ${V_AUTH}"
          elif [ -n "$(echo "$V_AUTH" | grep TunnelSecret)" ]; then
            args="tunnel --region us --edge-ip-version auto --config ${FILE_PATH}/tunnel.yml run"
          else
            args="tunnel --region us --edge-ip-version auto --no-autoupdate --protocol http2 --logfile ${FILE_PATH}/boot.log --loglevel info --url http://localhost:${V_PORT}"
          fi
        fi
        ;;
    esac
  }

  generate_config
  v_type
  args
}

# generate_pm2_file
generate_pm2_file() {
  server_randomness=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 5)
  web_randomness=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 5)
  npm_randomness=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 5)

  if [ "${OPENSERVER}" -eq 1 ] && [ -e "${FILE_PATH}/server" ]; then
    mv ${FILE_PATH}/server ${FILE_PATH}/${server_randomness} && sleep 1
  fi
  if [ -e "${FILE_PATH}/web" ]; then
    mv ${FILE_PATH}/web ${FILE_PATH}/${web_randomness} && sleep 1
  fi

  if [ -n "${NSERVER}" ] && [ -n "${NKEY}" ] && [ -e "${FILE_PATH}/npm" ]; then
    mv ${FILE_PATH}/npm ${FILE_PATH}/${npm_randomness}
    case "$NVERSION" in
      "V0" )
        tlsPorts=("443" "8443" "2096" "2087" "2083" "2053")
        if [[ " ${tlsPorts[@]} " =~ " ${NPORT} " ]]; then
          NTLS="--tls"
        else
          NTLS=""
        fi
        NRUNS="${FILE_PATH}/${npm_randomness} -s ${NSERVER}:${NPORT} -p ${NKEY} ${NTLS} --report-delay=4 --disable-auto-update"
        ;;
      "V1" )
        tlsPorts=("443" "8443" "2096" "2087" "2083" "2053")
        if [[ " ${tlsPorts[@]} " =~ " ${NPORT} " ]]; then
          NTLS="true"
        else
          NTLS="false"
        fi
        cat > ${FILE_PATH}/config.yml << ABC
client_secret: $NKEY
debug: false
disable_auto_update: true
disable_command_execute: false
disable_force_update: true
disable_nat: false
disable_send_query: false
gpu: false
insecure_tls: false
ip_report_period: 1800
report_delay: 4
server: $NSERVER:$NPORT
skip_connection_count: false
skip_procs_count: false
temperature: false
tls: $NTLS
use_gitee_to_upgrade: false
use_ipv6_country_code: false
uuid: $UUID
ABC
        NRUNS="${FILE_PATH}/${npm_randomness} -c ${FILE_PATH}/config.yml"
        ;;
    esac
  fi

  cat > ${FILE_PATH}/ecosystem.config.js << ABC
module.exports = {
  "apps":[
      {
          "name":"web",
          "script":"${FILE_PATH}/${web_randomness} run -c ${FILE_PATH}/out.json"
ABC
  if [ "${OPENSERVER}" -eq 1 ]; then
    cat >> ${FILE_PATH}/ecosystem.config.js << DEF
      },
      {
          "name":"server",
          "script":"${FILE_PATH}/${server_randomness} ${args}",
DEF
  fi
  if [ -n "${NSERVER}" ] && [ -n "${NKEY}" ]; then
    cat >> ${FILE_PATH}/ecosystem.config.js << GHI
      },
      {
          "name":"npm",
          "script":"${NRUNS}",
GHI
  fi
  cat >> ${FILE_PATH}/ecosystem.config.js << JKL
      }
  ]
}
JKL
}

# ===============================
# 函数：get_country_code
# 作用：
# 1. 按顺序尝试多个 ipconfig 接口
# 2. 任意一个成功即返回国家码
# 3. 全部失败返回空
# ===============================
get_country_code() {
    local cc
    #第一优先级
    cc=$(curl -s --max-time 2 "https://ipconfig.ggff.net")
    if [[ -n "$cc" ]]; then
        echo "$cc"
        return 0
    fi
    #第二优先级
    cc=$(curl -s --max-time 2 "https://ipconfig.lgbts.hidns.vip")
    if [[ -n "$cc" ]]; then
        echo "$cc"
        return 0
    fi
    #第三优先级
    cc=$(curl -s --max-time 2 "https://ipconfig.de5.net")
    if [[ -n "$cc" ]]; then
        echo "$cc"
        return 0
    fi
    # 全部失败 → 返回联合国
    echo "🇺🇳 联合国"
    return 0
}

fetch_and_parse() {
    local url="$1"
    local json_key="$2"

    IP_INFO=$(curl -s "$url")

    # 判断 API 是否返回了预期字段
    if echo "$IP_INFO" | grep -q "\"${json_key}\""; then
        
        # ISP_NAME：保留你原有的备用解析逻辑        
        if [[ "$json_key" == "ip" ]]; then
            ISP_NAME=$(echo "$IP_INFO" | sed -n 's/.*"isp": *"\([^"]*\).*/\1/p' \
                | sed -e 's/[ ,\.]/_/g; s/__*/_/g; s/^_//; s/_$//')
        else
            ISP_NAME=$(echo "$IP_INFO" | sed -n 's/.*"isp": *"\([^"]*\).*/\1/p' \
                | sed -e 's/[ ,\.]/_/g; s/__*/_/g; s/^_//; s/_$//')
        fi
        
        # COUNTRY_CODE：用get_country_code调用        
        COUNTRY_CODE=$(get_country_code) || return 1
        
        # 成功条件
        if [[ -n "$ISP_NAME" && -n "$COUNTRY_CODE" ]]; then
            export ISP="${COUNTRY_CODE}-${ISP_NAME}"
            return 0
        fi
    fi

    return 1
}

# get isp
get_isp_code() {
    local API_STATUS=1
    if fetch_and_parse "https://api.ip.sb/geoip" "ip"; then
        API_STATUS=0
    elif fetch_and_parse "http://ip-api.com/json" "query"; then
        API_STATUS=0
    elif [[ -n "$MYIP_URL" ]] && fetch_and_parse "${MYIP_URL}" "ip"; then
        API_STATUS=0
    fi

    if [[ "$API_STATUS" -eq 0 ]]; then
        return 0
    else
        export ISP="🇺🇳 联合国"
        return 1
    fi
}

# run
run_processes() {
  generate_pm2_file

  if [ -e "${FILE_PATH}/ecosystem.config.js" ]; then
    pm2 start ${FILE_PATH}/ecosystem.config.js
  fi

  sleep 30

  check_hostname_change && sleep 2

  if [ -n "$SURL" ]; then
    upload >/dev/null 2>&1 &
  else
    build_urls
  fi
}

# check_hostname
check_hostname_change() {
  echo "DEBUG: ISP=$ISP"
  if [ -s "${FILE_PATH}/boot.log" ]; then
    export V_DOMAIN=$(cat ${FILE_PATH}/boot.log | grep -o "info.*https://.*trycloudflare.com" | sed "s@.*https://@@g" | tail -n 1)
  fi
  if [ -n "${MY_DOMAIN}" ] && [ -z "${V_DOMAIN}" ]; then
    export V_DOMAIN="${MY_DOMAIN}"
  fi
  export UPLOAD_DATA="vless://${UUID}@${CF_IP}:${CFPORT}?host=${V_DOMAIN}&path=%2F${VLPATH}%3Fed%3D2048&type=ws&encryption=none&security=tls&sni=${V_DOMAIN}#${ISP}-${SNAME}"
}

# build_urls
build_urls() {
  if [ -n "${UPLOAD_DATA}" ]; then
    echo -e "${UPLOAD_DATA}" | base64 | tr -d '\n' > "${FILE_PATH}/log.txt"
  fi
}

# upload
upload_subscription() {
  if command -v curl &> /dev/null; then
    response=$(curl -s -X POST -H "Content-Type: application/json" -d "{\"URL_NAME\":\"$SNAME\",\"URL\":\"$UPLOAD_DATA\"}" $SURL)
  elif command -v wget &> /dev/null; then
    response=$(wget -qO- --post-data="{\"URL_NAME\":\"$SNAME\",\"URL\":\"$UPLOAD_DATA\"}" --header="Content-Type: application/json" $SURL)
  fi
}

export previousargoDomain=""
upload() {
  if [ ${OPENSERVER} -eq 1 ] && [ -z "${V_AUTH}" ]; then
    while true; do
      if [[ "$previousargoDomain" == "$V_DOMAIN" ]]; then
        echo "domain name has not been updated, no need to upload" > /dev/null
      else
        upload_subscription
        build_urls
        export previousargoDomain="$V_DOMAIN"
      fi
      sleep 60
      check_hostname_change && sleep 2
    done
  else
    upload_subscription
    build_urls
  fi
}

# main
main() {
  initialize_downloads
  get_isp_code
  my_config
  run_processes
}
main
