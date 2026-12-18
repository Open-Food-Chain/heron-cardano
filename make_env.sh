rm -f .env
touch .env

echo "Enter your Postgresql username:"
read POSTGRES_USER
echo "Enter your Postgresql password:"
read POSTGRES_PASSWORD

echo "Enter the Cardano network (preprod or mainnet):"
read CARDANO_NETWORK
echo "Enter your Demeter API key (set it yourself, do not share it):"
read -s DEMETER_API_KEY

FERNET_KEY=$(openssl rand -base64 32)

echo "Generated Fernet encryption key:"
echo "$FERNET_KEY"

echo "POSTGRES_USER="$POSTGRES_USER >> .env
echo "POSTGRES_PASSWORD="$POSTGRES_PASSWORD >> .env
echo "CARDANO_NETWORK="$CARDANO_NETWORK >> .env
echo "DEMETER_API_KEY="$DEMETER_API_KEY >> .env
echo "WALLET_ENCRYPTION_KEY="$FERNET_KEY >> .env


